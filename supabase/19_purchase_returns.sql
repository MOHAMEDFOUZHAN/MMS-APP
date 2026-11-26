-- ====================================================================
-- 19_purchase_returns.sql
-- Purchase Return / Invoice Return (Debit Note) Engine & Reporting
-- Supports whole invoice return or itemized material return,
-- automatic stock reversal, invoice amount tallying, and return reporting.
-- ====================================================================

-- 1. Add return tracking columns to invoices table if not already present
ALTER TABLE public.invoices ADD COLUMN IF NOT EXISTS returned_amount NUMERIC(15, 2) NOT NULL DEFAULT 0.00;
ALTER TABLE public.invoices ADD COLUMN IF NOT EXISTS return_status TEXT NOT NULL DEFAULT 'NONE'; -- 'NONE', 'PARTIAL', 'FULL'

-- 2. Add returned_quantity to invoice_items table
ALTER TABLE public.invoice_items ADD COLUMN IF NOT EXISTS returned_quantity NUMERIC(15, 3) NOT NULL DEFAULT 0.000;

-- 3. Create purchase_returns header table
CREATE TABLE IF NOT EXISTS public.purchase_returns (
    id BIGSERIAL PRIMARY KEY,
    return_no TEXT NOT NULL UNIQUE,
    return_date DATE NOT NULL DEFAULT CURRENT_DATE,
    invoice_id BIGINT NOT NULL REFERENCES public.invoices(id) ON DELETE RESTRICT,
    invoice_no TEXT NOT NULL,
    vendor TEXT NOT NULL,
    brand TEXT,
    return_type TEXT NOT NULL DEFAULT 'PARTIAL', -- 'FULL' or 'PARTIAL'
    total_items_returned INT NOT NULL DEFAULT 0,
    total_returned_qty NUMERIC(15, 3) NOT NULL DEFAULT 0.000,
    total_excl_tax NUMERIC(15, 2) NOT NULL DEFAULT 0.00,
    total_gst NUMERIC(15, 2) NOT NULL DEFAULT 0.00,
    total_igst NUMERIC(15, 2) NOT NULL DEFAULT 0.00,
    round_off_value NUMERIC(15, 2) NOT NULL DEFAULT 0.00,
    grand_total NUMERIC(15, 2) NOT NULL DEFAULT 0.00, -- Total Debit Note Amount
    reason TEXT NOT NULL DEFAULT 'Quality Defect / Rejected',
    remarks TEXT,
    status TEXT NOT NULL DEFAULT 'COMPLETED', -- 'COMPLETED', 'CANCELLED'
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- 4. Create purchase_return_items line item table
CREATE TABLE IF NOT EXISTS public.purchase_return_items (
    id BIGSERIAL PRIMARY KEY,
    return_id BIGINT NOT NULL REFERENCES public.purchase_returns(id) ON DELETE CASCADE,
    invoice_item_id BIGINT REFERENCES public.invoice_items(id) ON DELETE SET NULL,
    invoice_id BIGINT NOT NULL REFERENCES public.invoices(id) ON DELETE RESTRICT,
    material TEXT NOT NULL, -- Material Code
    description TEXT,
    category TEXT,
    unit TEXT NOT NULL DEFAULT 'kg',
    invoiced_quantity NUMERIC(15, 3) NOT NULL,
    returned_quantity NUMERIC(15, 3) NOT NULL CHECK (returned_quantity > 0),
    unit_price NUMERIC(15, 2) NOT NULL DEFAULT 0.00,
    discount_percentage NUMERIC(5, 2) NOT NULL DEFAULT 0.00,
    gst_percentage NUMERIC(5, 2) NOT NULL DEFAULT 0.00,
    igst_percentage NUMERIC(5, 2) NOT NULL DEFAULT 0.00,
    item_subtotal NUMERIC(15, 2) NOT NULL DEFAULT 0.00,
    item_gst_value NUMERIC(15, 2) NOT NULL DEFAULT 0.00,
    item_igst_value NUMERIC(15, 2) NOT NULL DEFAULT 0.00,
    item_total NUMERIC(15, 2) NOT NULL DEFAULT 0.00,
    lot_no TEXT,
    batch_no TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- 5. Indexes for fast search and report generation
CREATE INDEX IF NOT EXISTS idx_purchase_returns_invoice_id ON public.purchase_returns(invoice_id);
CREATE INDEX IF NOT EXISTS idx_purchase_returns_date ON public.purchase_returns(return_date);
CREATE INDEX IF NOT EXISTS idx_purchase_returns_vendor ON public.purchase_returns(vendor);
CREATE INDEX IF NOT EXISTS idx_purchase_returns_return_no ON public.purchase_returns(return_no);
CREATE INDEX IF NOT EXISTS idx_purchase_return_items_return_id ON public.purchase_return_items(return_id);
CREATE INDEX IF NOT EXISTS idx_purchase_return_items_material ON public.purchase_return_items(material);

-- 6. Enable RLS and setup permissive policies for authenticated and anon users
ALTER TABLE public.purchase_returns ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.purchase_return_items ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
    DROP POLICY IF EXISTS "Enable all access for purchase_returns" ON public.purchase_returns;
    CREATE POLICY "Enable all access for purchase_returns" ON public.purchase_returns
        FOR ALL USING (true) WITH CHECK (true);

    DROP POLICY IF EXISTS "Enable all access for purchase_return_items" ON public.purchase_return_items;
    CREATE POLICY "Enable all access for purchase_return_items" ON public.purchase_return_items
        FOR ALL USING (true) WITH CHECK (true);
END $$;

-- 7. Stored Procedure: create_purchase_return
-- Atomically processes purchase return, deducts stock from materials & material_lots,
-- updates invoice returned_amount & return_status, and tallies financial totals.
CREATE OR REPLACE FUNCTION public.create_purchase_return(
    p_return JSONB,
    p_items JSONB,
    p_idempotency_key TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_idempotency_key TEXT;
    v_cached_response JSONB;
    v_invoice_id BIGINT;
    v_inv_no TEXT;
    v_vendor TEXT;
    v_brand TEXT;
    v_return_id BIGINT;
    v_return_no TEXT;
    v_return_date DATE;
    v_reason TEXT;
    v_remarks TEXT;
    v_return_type TEXT;
    v_round_off NUMERIC(15, 2);
    
    v_calc_subtotal NUMERIC(15, 2) := 0;
    v_calc_gst_total NUMERIC(15, 2) := 0;
    v_calc_igst_total NUMERIC(15, 2) := 0;
    v_final_grand_total NUMERIC(15, 2) := 0;
    v_total_ret_qty NUMERIC(15, 3) := 0;
    v_items_count INT := 0;
    
    v_item RECORD;
    v_inv_item RECORD;
    v_mat_code TEXT;
    v_mat_desc TEXT;
    v_unit TEXT;
    v_inv_qty NUMERIC(15, 3);
    v_prev_ret_qty NUMERIC(15, 3);
    v_max_returnable NUMERIC(15, 3);
    v_ret_qty NUMERIC(15, 3);
    v_price NUMERIC(15, 2);
    v_disc_pct NUMERIC(5, 2);
    v_gst_pct NUMERIC(5, 2);
    v_igst_pct NUMERIC(5, 2);
    v_lot_no TEXT;
    
    v_gross NUMERIC(15, 2);
    v_disc NUMERIC(15, 2);
    v_net NUMERIC(15, 2);
    v_gst_val NUMERIC(15, 2);
    v_igst_val NUMERIC(15, 2);
    v_line_total NUMERIC(15, 2);
    
    v_mat_id BIGINT;
    v_total_inv_items INT;
    v_fully_returned_items INT;
    v_new_return_status TEXT;
    v_new_returned_amount NUMERIC(15, 2);
    v_inv_final_total NUMERIC(15, 2);
    v_result JSONB;
BEGIN
    v_idempotency_key := COALESCE(p_idempotency_key, p_return->>'idempotency_key');

    -- Idempotency check
    IF v_idempotency_key IS NOT NULL AND TRIM(v_idempotency_key) != '' THEN
        SELECT response INTO v_cached_response 
        FROM idempotency_keys 
        WHERE idempotency_key = v_idempotency_key AND status = 'completed';

        IF v_cached_response IS NOT NULL THEN
            RETURN v_cached_response;
        END IF;
    END IF;

    v_invoice_id := (p_return->>'invoice_id')::BIGINT;
    IF v_invoice_id IS NULL THEN
        RAISE EXCEPTION 'Invoice ID is required for purchase return.';
    END IF;

    -- Fetch and lock invoice
    SELECT invoice_no, vendor, brand, final_total, returned_amount
    INTO v_inv_no, v_vendor, v_brand, v_inv_final_total, v_new_returned_amount
    FROM public.invoices
    WHERE id = v_invoice_id
    FOR UPDATE;

    IF v_inv_no IS NULL THEN
        RAISE EXCEPTION 'Invoice with ID % not found.', v_invoice_id;
    END IF;

    v_return_date := COALESCE((p_return->>'return_date')::DATE, CURRENT_DATE);
    v_reason := COALESCE(p_return->>'reason', 'Quality Defect / Rejected');
    v_remarks := p_return->>'remarks';
    v_return_type := COALESCE(p_return->>'return_type', 'PARTIAL');
    v_round_off := COALESCE((p_return->>'round_off_value')::NUMERIC, 0.00);

    -- Generate Return No if not provided or empty
    v_return_no := TRIM(COALESCE(p_return->>'return_no', ''));
    IF v_return_no = '' THEN
        v_return_no := 'PR-' || TO_CHAR(v_return_date, 'YYYYMMDD') || '-' || LPAD(FLOOR(RANDOM() * 900 + 100)::TEXT, 3, '0');
    END IF;

    -- Ensure unique return_no
    IF EXISTS (SELECT 1 FROM public.purchase_returns WHERE return_no = v_return_no) THEN
        v_return_no := v_return_no || '-' || SUBSTRING(MD5(RANDOM()::TEXT), 1, 4);
    END IF;

    -- Insert Purchase Return Header (temporary 0 totals)
    INSERT INTO public.purchase_returns (
        return_no,
        return_date,
        invoice_id,
        invoice_no,
        vendor,
        brand,
        return_type,
        total_items_returned,
        total_returned_qty,
        total_excl_tax,
        total_gst,
        total_igst,
        round_off_value,
        grand_total,
        reason,
        remarks,
        status
    ) VALUES (
        v_return_no,
        v_return_date,
        v_invoice_id,
        v_inv_no,
        v_vendor,
        v_brand,
        v_return_type,
        0, 0, 0, 0, 0,
        v_round_off,
        0,
        v_reason,
        v_remarks,
        'COMPLETED'
    ) RETURNING id INTO v_return_id;

    -- Process Line Items
    FOR v_item IN SELECT * FROM jsonb_to_recordset(p_items) AS x(
        invoice_item_id BIGINT,
        material TEXT,
        description TEXT,
        category TEXT,
        unit TEXT,
        returned_quantity NUMERIC,
        unit_price NUMERIC,
        discount_percentage NUMERIC,
        gst_percentage NUMERIC,
        igst_percentage NUMERIC,
        lot_no TEXT,
        batch_no TEXT
    )
    LOOP
        v_ret_qty := COALESCE(v_item.returned_quantity, 0);
        IF v_ret_qty <= 0 THEN
            CONTINUE; -- Skip items with 0 return quantity
        END IF;

        v_mat_code := TRIM(v_item.material);

        -- Fetch invoice item to validate returnable quantity
        IF v_item.invoice_item_id IS NOT NULL THEN
            SELECT id, quantity, returned_quantity, unit_price, discount_percentage, gst_percentage, igst_percentage, unit, lot_no
            INTO v_inv_item
            FROM public.invoice_items
            WHERE id = v_item.invoice_item_id AND invoice_id = v_invoice_id
            FOR UPDATE;
        ELSE
            SELECT id, quantity, returned_quantity, unit_price, discount_percentage, gst_percentage, igst_percentage, unit, lot_no
            INTO v_inv_item
            FROM public.invoice_items
            WHERE LOWER(material) = LOWER(v_mat_code) AND invoice_id = v_invoice_id
            LIMIT 1
            FOR UPDATE;
        END IF;

        IF v_inv_item.id IS NULL THEN
            RAISE EXCEPTION 'Invoice item for material % not found in invoice %.', v_mat_code, v_inv_no;
        END IF;

        v_inv_qty := v_inv_item.quantity;
        v_prev_ret_qty := v_inv_item.returned_quantity;
        v_max_returnable := v_inv_qty - v_prev_ret_qty;

        IF v_ret_qty > v_max_returnable + 0.0001 THEN
            RAISE EXCEPTION 'Return quantity % exceeds maximum returnable quantity % for material %.', v_ret_qty, v_max_returnable, v_mat_code;
        END IF;

        -- Use rates from invoice item if not explicitly provided
        v_price := COALESCE(v_item.unit_price, v_inv_item.unit_price, 0);
        v_disc_pct := COALESCE(v_item.discount_percentage, v_inv_item.discount_percentage, 0);
        v_gst_pct := COALESCE(v_item.gst_percentage, v_inv_item.gst_percentage, 0);
        v_igst_pct := COALESCE(v_item.igst_percentage, v_inv_item.igst_percentage, 0);
        v_unit := COALESCE(NULLIF(v_item.unit, ''), v_inv_item.unit, 'kg');
        v_lot_no := COALESCE(NULLIF(v_item.lot_no, ''), v_inv_item.lot_no, '');
        v_mat_desc := TRIM(COALESCE(v_item.description, v_mat_code));

        -- Item financial calculation
        v_gross := ROUND(v_ret_qty * v_price, 2);
        v_disc := ROUND(v_gross * (v_disc_pct / 100.0), 2);
        v_net := v_gross - v_disc;
        
        IF v_igst_pct > 0 THEN
            v_igst_val := ROUND(v_net * (v_igst_pct / 100.0), 2);
            v_gst_val := 0;
        ELSE
            v_igst_val := 0;
            v_gst_val := ROUND(v_net * (v_gst_pct / 100.0), 2);
        END IF;

        v_line_total := v_net + v_gst_val + v_igst_val;

        v_calc_subtotal := v_calc_subtotal + v_net;
        v_calc_gst_total := v_calc_gst_total + v_gst_val;
        v_calc_igst_total := v_calc_igst_total + v_igst_val;
        v_total_ret_qty := v_total_ret_qty + v_ret_qty;
        v_items_count := v_items_count + 1;

        -- Insert return item
        INSERT INTO public.purchase_return_items (
            return_id,
            invoice_item_id,
            invoice_id,
            material,
            description,
            category,
            unit,
            invoiced_quantity,
            returned_quantity,
            unit_price,
            discount_percentage,
            gst_percentage,
            igst_percentage,
            item_subtotal,
            item_gst_value,
            item_igst_value,
            item_total,
            lot_no,
            batch_no
        ) VALUES (
            v_return_id,
            v_inv_item.id,
            v_invoice_id,
            v_mat_code,
            v_mat_desc,
            v_item.category,
            v_unit,
            v_inv_qty,
            v_ret_qty,
            v_price,
            v_disc_pct,
            v_gst_pct,
            v_igst_pct,
            v_net,
            v_gst_val,
            v_igst_val,
            v_line_total,
            v_lot_no,
            COALESCE(v_item.batch_no, v_lot_no)
        );

        -- Update invoice_items returned quantity
        UPDATE public.invoice_items
        SET returned_quantity = returned_quantity + v_ret_qty
        WHERE id = v_inv_item.id;

        -- Atomically decrement stock from materials inventory
        UPDATE public.materials
        SET quantity = GREATEST(0, quantity - v_ret_qty),
            last_updated = CURRENT_TIMESTAMP
        WHERE LOWER(material_code) = LOWER(v_mat_code);

        -- Decrement from material_lots if tracked
        UPDATE public.material_lots
        SET available_quantity = GREATEST(0, available_quantity - v_ret_qty)
        WHERE invoice_id = v_invoice_id AND LOWER(material_code) = LOWER(v_mat_code);

    END LOOP;

    IF v_items_count = 0 THEN
        RAISE EXCEPTION 'No valid items with returned quantity > 0 provided.';
    END IF;

    -- Calculate grand total of return
    v_final_grand_total := ROUND(v_calc_subtotal + v_calc_gst_total + v_calc_igst_total, 2) + v_round_off;

    -- Update purchase return header totals
    UPDATE public.purchase_returns
    SET total_items_returned = v_items_count,
        total_returned_qty = v_total_ret_qty,
        total_excl_tax = v_calc_subtotal,
        total_gst = v_calc_gst_total,
        total_igst = v_calc_igst_total,
        grand_total = v_final_grand_total
    WHERE id = v_return_id;

    -- Determine new invoice return status
    SELECT COUNT(*), COUNT(CASE WHEN returned_quantity >= quantity - 0.0001 THEN 1 END)
    INTO v_total_inv_items, v_fully_returned_items
    FROM public.invoice_items
    WHERE invoice_id = v_invoice_id;

    IF v_fully_returned_items >= v_total_inv_items THEN
        v_new_return_status := 'FULL';
    ELSE
        v_new_return_status := 'PARTIAL';
    END IF;

    v_new_returned_amount := v_new_returned_amount + v_final_grand_total;

    -- Update invoice header with returned amount and status
    UPDATE public.invoices
    SET returned_amount = v_new_returned_amount,
        return_status = v_new_return_status
    WHERE id = v_invoice_id;

    v_result := jsonb_build_object(
        'success', true,
        'return_id', v_return_id,
        'return_no', v_return_no,
        'invoice_id', v_invoice_id,
        'invoice_no', v_inv_no,
        'total_items_returned', v_items_count,
        'total_returned_qty', v_total_ret_qty,
        'total_excl_tax', v_calc_subtotal,
        'total_gst', v_calc_gst_total,
        'total_igst', v_calc_igst_total,
        'grand_total', v_final_grand_total,
        'invoice_original_total', v_inv_final_total,
        'invoice_returned_amount', v_new_returned_amount,
        'invoice_net_balance', GREATEST(0, v_inv_final_total - v_new_returned_amount),
        'return_status', v_new_return_status
    );

    -- Store idempotency cache
    IF v_idempotency_key IS NOT NULL AND TRIM(v_idempotency_key) != '' THEN
        INSERT INTO idempotency_keys (idempotency_key, status, response, created_at)
        VALUES (v_idempotency_key, 'completed', v_result, CURRENT_TIMESTAMP)
        ON CONFLICT (idempotency_key) DO UPDATE
        SET status = 'completed', response = v_result;
    END IF;

    RETURN v_result;
END;
$$;
