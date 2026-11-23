-- ====================================================================
-- 15_tea_type_and_vendor_integration.sql
-- Integrates Tea Type (CTC, Green, Orthodox, etc.) into Invoices, Materials,
-- Transfers, and Tea Consumption with Vendor prominence.
-- ====================================================================

-- 1. Add tea_type column to tables if not exists
ALTER TABLE public.invoice_items ADD COLUMN IF NOT EXISTS tea_type TEXT;
ALTER TABLE public.materials ADD COLUMN IF NOT EXISTS tea_type TEXT;
ALTER TABLE public.transfers ADD COLUMN IF NOT EXISTS tea_type TEXT;
ALTER TABLE public.tea_consumption_ledger ADD COLUMN IF NOT EXISTS tea_type TEXT;

-- 2. Helper function to detect tea type based on material code & description
CREATE OR REPLACE FUNCTION public.detect_tea_type(p_code TEXT, p_desc TEXT)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    v_combined TEXT;
BEGIN
    v_combined := UPPER(COALESCE(p_desc, '') || ' ' || COALESCE(p_code, ''));
    
    -- Green Tea indicators (from factory notes: MONGRA, MONGRA 1, MASDHANA, NORMAL, GREEN)
    IF v_combined ~* '(MONGRA|MASDANA|MASDHANA|GREEN|MATCHA)' THEN
        RETURN 'Green';
    END IF;

    -- Orthodox indicators
    IF v_combined ~* 'ORTHODOX' THEN
        RETURN 'Orthodox';
    END IF;

    -- CTC indicators (from factory notes: BOP, BP, BOPL, BOPS, BOPSM, PD, RD, SRD, PF, PO/PF, J.P, ASSAM, CTC)
    IF v_combined ~* '(BOP|BP|BOPL|BOPS|PD|RD|SRD|PF|ASSAM|CTC|PEKOE|DUST|FANNINGS|BIJLEEJAN|BONPITHA|DOOMNI|HOOKMOL|SHALMARI|SREESIBBARI)' THEN
        RETURN 'CTC';
    END IF;

    -- Other tea varieties
    IF v_combined ~* '(WHITE TEA|LIME TEA|LEMON TEA|PREMIX TEA)' THEN
        RETURN 'Other Tea';
    END IF;

    -- Fallback for tea flowers/grinding
    IF v_combined ~* '(TEA FLOWER|TEA GRINDING|TEA)' THEN
        RETURN 'Other Tea';
    END IF;

    RETURN 'Other';
END;
$$;

-- 3. Backfill materials & transfers tea_type
UPDATE public.materials
SET tea_type = public.detect_tea_type(material_code, description)
WHERE (tea_type IS NULL OR TRIM(tea_type) = '')
  AND (UPPER(category) LIKE '%TEA%' OR UPPER(description) LIKE '%TEA%' 
       OR public.detect_tea_type(material_code, description) IN ('CTC', 'Green', 'Orthodox'));

UPDATE public.transfers
SET tea_type = public.detect_tea_type(code, description)
WHERE (tea_type IS NULL OR TRIM(tea_type) = '')
  AND (UPPER(department) = 'TEA' OR UPPER(category) LIKE '%TEA%');

-- 4. Update get_tea_eligible_materials() to include tea_type
DROP FUNCTION IF EXISTS public.get_tea_eligible_materials();

CREATE OR REPLACE FUNCTION public.get_tea_eligible_materials()
RETURNS TABLE (
    material_code TEXT,
    description TEXT,
    category TEXT,
    unit TEXT,
    net_transferred NUMERIC,
    total_consumed NUMERIC,
    current_balance NUMERIC,
    vendor_name TEXT,
    tea_type TEXT
) 
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
    RETURN QUERY
    WITH tea_transfers AS (
        SELECT 
            TRIM(t.code) as m_code,
            MAX(TRIM(t.description)) as m_desc,
            MAX(TRIM(t.units)) as m_unit,
            MAX(TRIM(COALESCE(t.category, 'TEA'))) as m_cat,
            MAX(TRIM(COALESCE(t.tea_type, ''))) as m_tea_type,
            COALESCE(SUM(t.outward), 0) as total_rcvd,
            COALESCE(SUM(t.return_units), 0) as total_ret
        FROM public.transfers t
        WHERE UPPER(TRIM(COALESCE(t.department, ''))) = 'TEA'
          AND TRIM(COALESCE(t.code, '')) != ''
        GROUP BY TRIM(t.code)
    ),
    tea_consumed AS (
        SELECT 
            TRIM(c.material_code) as m_code,
            COALESCE(SUM(c.consumed_qty), 0) as total_cons
        FROM public.tea_consumption_ledger c
        WHERE TRIM(COALESCE(c.material_code, '')) != ''
        GROUP BY TRIM(c.material_code)
    )
    SELECT 
        tt.m_code as material_code,
        COALESCE(NULLIF(TRIM(m.description), ''), tt.m_desc, tt.m_code) as description,
        COALESCE(NULLIF(TRIM(m.category), ''), tt.m_cat, 'TEA') as category,
        COALESCE(NULLIF(TRIM(m.unit), ''), tt.m_unit, 'kg') as unit,
        ROUND((tt.total_rcvd - tt.total_ret)::NUMERIC, 3) as net_transferred,
        ROUND(COALESCE(tc.total_cons, 0)::NUMERIC, 3) as total_consumed,
        ROUND((tt.total_rcvd - tt.total_ret - COALESCE(tc.total_cons, 0))::NUMERIC, 3) as current_balance,
        public.get_material_vendor(tt.m_code, COALESCE(m.description, tt.m_desc, '')) as vendor_name,
        COALESCE(NULLIF(TRIM(m.tea_type), ''), NULLIF(TRIM(tt.m_tea_type), ''), public.detect_tea_type(tt.m_code, COALESCE(m.description, tt.m_desc, ''))) as tea_type
    FROM tea_transfers tt
    LEFT JOIN public.materials m ON TRIM(m.material_code) = tt.m_code
    LEFT JOIN tea_consumed tc ON tc.m_code = tt.m_code
    WHERE tt.total_rcvd > 0.0001
      AND (tt.total_rcvd - tt.total_ret - COALESCE(tc.total_cons, 0)) > 0.0001
    ORDER BY description ASC, material_code ASC;
END;
$$;

-- 5. Update create_purchase stored procedure to support tea_type in p_items
CREATE OR REPLACE FUNCTION public.create_purchase(
    p_invoice JSONB,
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
    v_calc_subtotal NUMERIC(15, 2) := 0;
    v_calc_gst_total NUMERIC(15, 2) := 0;
    v_calc_igst_total NUMERIC(15, 2) := 0;
    v_final_grand_total NUMERIC(15, 2) := 0;
    v_final_total NUMERIC(15, 2) := 0;
    
    v_item RECORD;
    v_mat_id BIGINT;
    v_mat_code TEXT;
    v_mat_name TEXT;
    v_category TEXT;
    v_unit TEXT;
    v_qty NUMERIC(15, 3);
    v_unit_price NUMERIC(15, 2);
    v_disc_pct NUMERIC(5, 2);
    v_gst_pct NUMERIC(5, 2);
    v_igst_pct NUMERIC(5, 2);
    v_lot_no TEXT;
    v_hsn_sac TEXT;
    v_grade TEXT;
    v_brand TEXT;
    v_tea_type TEXT;
    v_reorder_level NUMERIC(15, 3);
    v_p_date DATE;
    v_e_date DATE;
    
    v_gross_amount NUMERIC(15, 2);
    v_discount_amount NUMERIC(15, 2);
    v_net_amount NUMERIC(15, 2);
    v_item_gst NUMERIC(15, 2);
    v_item_igst NUMERIC(15, 2);
    v_item_total NUMERIC(15, 2);
    
    v_mat_exists BOOLEAN;
    v_existing_code_for_desc TEXT;
    v_result JSONB;
    v_inv_date DATE;
BEGIN
    v_idempotency_key := COALESCE(p_idempotency_key, p_invoice->>'idempotency_key');

    -- Idempotency check
    IF v_idempotency_key IS NOT NULL AND TRIM(v_idempotency_key) != '' THEN
        SELECT response INTO v_cached_response 
        FROM idempotency_keys 
        WHERE idempotency_key = v_idempotency_key AND status = 'completed';

        IF v_cached_response IS NOT NULL THEN
            RETURN v_cached_response;
        END IF;
    END IF;

    v_inv_date := (p_invoice->>'date')::DATE;

    -- Check if invoice_no already exists
    SELECT id INTO v_invoice_id 
    FROM invoices 
    WHERE invoice_no = TRIM(p_invoice->>'invoice_no')
    LIMIT 1;

    IF v_invoice_id IS NOT NULL THEN
        SELECT jsonb_build_object(
            'success', true,
            'invoice_id', id,
            'subtotal', total_excl_tax,
            'total_gst', total_gst,
            'total_igst', total_igst,
            'grand_total', grand_total,
            'final_total', final_total,
            'is_duplicate', true
        ) INTO v_result
        FROM invoices WHERE id = v_invoice_id;
        RETURN v_result;
    END IF;

    -- Insert Invoice Header
    INSERT INTO invoices (
        purchase_id,
        date,
        invoice_no,
        vendor,
        brand,
        no_of_items,
        total_excl_tax,
        total_gst,
        total_igst,
        cgst_percent,
        sgst_percent,
        round_off_value,
        grand_total,
        final_total,
        payment_status,
        remarks
    ) VALUES (
        p_invoice->>'purchase_id',
        v_inv_date,
        p_invoice->>'invoice_no',
        p_invoice->>'vendor',
        p_invoice->>'brand',
        COALESCE((p_invoice->>'no_of_items')::INT, jsonb_array_length(p_items)),
        0, 0, 0,
        COALESCE((p_invoice->>'cgst_percent')::NUMERIC, 0),
        COALESCE((p_invoice->>'sgst_percent')::NUMERIC, 0),
        COALESCE((p_invoice->>'round_off_value')::NUMERIC, 0),
        0, 0,
        COALESCE(p_invoice->>'payment_status', 'Pending'),
        p_invoice->>'remarks'
    ) RETURNING id INTO v_invoice_id;

    -- Process each invoice line item
    FOR v_item IN SELECT * FROM jsonb_to_recordset(p_items) AS x(
        material TEXT,
        description TEXT,
        category TEXT,
        unit TEXT,
        quantity NUMERIC,
        unit_price NUMERIC,
        discount_percentage NUMERIC,
        gst_percentage NUMERIC,
        igst_percentage NUMERIC,
        lot_no TEXT,
        purchase_date TEXT,
        expiry_date TEXT,
        hsn_sac TEXT,
        grade TEXT,
        brand TEXT,
        tea_type TEXT,
        reorder_level NUMERIC
    )
    LOOP
        v_mat_code := TRIM(v_item.material);
        v_mat_name := TRIM(COALESCE(v_item.description, v_mat_code));
        v_category := TRIM(COALESCE(v_item.category, 'Uncategorized'));
        v_unit := TRIM(COALESCE(v_item.unit, 'kg'));
        v_qty := COALESCE(v_item.quantity, 0);
        v_unit_price := COALESCE(v_item.unit_price, 0);
        v_disc_pct := COALESCE(v_item.discount_percentage, 0);
        v_gst_pct := COALESCE(v_item.gst_percentage, 0);
        v_igst_pct := COALESCE(v_item.igst_percentage, 0);
        v_lot_no := TRIM(COALESCE(v_item.lot_no, 'LOT-' || LPAD(EXTRACT(DOY FROM v_inv_date)::TEXT, 3, '0')));
        v_hsn_sac := TRIM(COALESCE(v_item.hsn_sac, ''));
        v_grade := UPPER(TRIM(COALESCE(v_item.grade, '')));
        v_brand := TRIM(COALESCE(v_item.brand, ''));
        v_tea_type := NULLIF(TRIM(COALESCE(v_item.tea_type, '')), '');
        IF v_tea_type IS NULL THEN
            v_tea_type := public.detect_tea_type(v_mat_code, v_mat_name);
        END IF;
        v_reorder_level := COALESCE(v_item.reorder_level, 0);
        
        IF v_item.purchase_date IS NOT NULL AND v_item.purchase_date != '' THEN
            v_p_date := (v_item.purchase_date)::DATE;
        ELSE
            v_p_date := v_inv_date;
        END IF;

        IF v_item.expiry_date IS NOT NULL AND v_item.expiry_date != '' THEN
            v_e_date := (v_item.expiry_date)::DATE;
        ELSE
            v_e_date := NULL;
        END IF;

        -- Calculations
        v_gross_amount := ROUND(v_qty * v_unit_price, 2);
        v_discount_amount := ROUND(v_gross_amount * (v_disc_pct / 100.0), 2);
        v_net_amount := v_gross_amount - v_discount_amount;
        
        IF v_igst_pct > 0 THEN
            v_item_igst := ROUND(v_net_amount * (v_igst_pct / 100.0), 2);
            v_item_gst := 0;
        ELSE
            v_item_igst := 0;
            v_item_gst := ROUND(v_net_amount * (v_gst_pct / 100.0), 2);
        END IF;
        
        v_item_total := v_net_amount + v_item_gst + v_item_igst;

        v_calc_subtotal := v_calc_subtotal + v_net_amount;
        v_calc_gst_total := v_calc_gst_total + v_item_gst;
        v_calc_igst_total := v_calc_igst_total + v_item_igst;

        -- Insert line item with tea_type, lot_no, batch_no, grade and brand
        INSERT INTO invoice_items (
            invoice_id, material, quantity, unit, unit_price,
            discount_percentage, gst_percentage, igst_percentage,
            item_subtotal, item_gst_value, item_igst_value, item_total,
            lot_no, batch_no, hsn_sac, grade, brand, tea_type
        ) VALUES (
            v_invoice_id, v_mat_code, v_qty, v_unit, v_unit_price,
            v_disc_pct, v_gst_pct, v_igst_pct,
            v_net_amount, v_item_gst, v_item_igst, v_item_total,
            v_lot_no, v_lot_no, v_hsn_sac, v_grade, v_brand, v_tea_type
        );

        -- Check Material Master existence by code
        SELECT id INTO v_mat_id 
        FROM materials 
        WHERE LOWER(material_code) = LOWER(v_mat_code) 
        FOR UPDATE;

        IF v_mat_id IS NOT NULL THEN
            -- Existing material: update stock, lot_no, and tea_type
            UPDATE materials
            SET description = COALESCE(NULLIF(description, ''), v_mat_name),
                quantity = quantity + v_qty,
                category = COALESCE(NULLIF(category, ''), v_category),
                unit = COALESCE(NULLIF(unit, ''), v_unit),
                reorder_level = CASE WHEN reorder_level > 0 THEN reorder_level ELSE v_reorder_level END,
                unit_price = CASE WHEN v_unit_price > 0 THEN v_unit_price ELSE unit_price END,
                purchase_date = v_p_date,
                expiry_date = COALESCE(v_e_date, expiry_date),
                lot_no = v_lot_no,
                hsn_sac = COALESCE(NULLIF(hsn_sac, ''), v_hsn_sac),
                grade = COALESCE(NULLIF(grade, ''), v_grade),
                tea_type = COALESCE(v_tea_type, tea_type),
                last_updated = CURRENT_TIMESTAMP
            WHERE id = v_mat_id;
        ELSE
            -- New material: check if description already exists (case-insensitive)
            SELECT material_code INTO v_existing_code_for_desc
            FROM materials
            WHERE LOWER(TRIM(description)) = LOWER(v_mat_name)
            LIMIT 1;

            IF v_existing_code_for_desc IS NOT NULL THEN
                RAISE EXCEPTION 'Material description "%" already exists (under code %).', v_mat_name, v_existing_code_for_desc;
            END IF;

            INSERT INTO materials (
                material_code, description, category, opening_stock,
                quantity, unit, unit_price, purchase_date, expiry_date,
                lot_no, reorder_level, hsn_sac, grade, tea_type, last_updated
            ) VALUES (
                v_mat_code, v_mat_name, v_category, 0.000,
                v_qty, v_unit, v_unit_price, v_p_date, v_e_date,
                v_lot_no, v_reorder_level, v_hsn_sac, v_grade, v_tea_type, CURRENT_TIMESTAMP
            ) RETURNING id INTO v_mat_id;
        END IF;

        -- Record lot in material_lots (Raw material LOT)
        INSERT INTO material_lots (
            material_id, material_code, lot_no, lot_date,
            initial_quantity, available_quantity, uom, invoice_id
        ) VALUES (
            v_mat_id, v_mat_code, v_lot_no, v_p_date,
            v_qty, v_qty, v_unit, v_invoice_id
        );
    END LOOP;

    -- Final invoice header update
    v_final_grand_total := ROUND(v_calc_subtotal + v_calc_gst_total + v_calc_igst_total, 2);
    v_final_total := v_final_grand_total + COALESCE((p_invoice->>'round_off_value')::NUMERIC, 0);

    UPDATE invoices
    SET total_excl_tax = v_calc_subtotal,
        total_gst = v_calc_gst_total,
        total_igst = v_calc_igst_total,
        grand_total = v_final_grand_total,
        final_total = v_final_total
    WHERE id = v_invoice_id;

    v_result := jsonb_build_object(
        'success', true,
        'invoice_id', v_invoice_id,
        'subtotal', v_calc_subtotal,
        'total_gst', v_calc_gst_total,
        'total_igst', v_calc_igst_total,
        'grand_total', v_final_grand_total,
        'final_total', v_final_total
    );

    -- Store idempotency result
    IF v_idempotency_key IS NOT NULL AND TRIM(v_idempotency_key) != '' THEN
        INSERT INTO idempotency_keys (idempotency_key, operation_type, user_id, device_id, status, response)
        VALUES (
            v_idempotency_key, 
            'invoice_create', 
            auth.uid(), 
            p_invoice->>'device_id', 
            'completed', 
            v_result
        ) ON CONFLICT (idempotency_key) DO UPDATE SET response = EXCLUDED.response;
    END IF;

    -- Audit log
    INSERT INTO audit_logs (user_id, operation, module, record_id, details)
    VALUES (auth.uid(), 'CREATE', 'invoices', v_invoice_id::TEXT, jsonb_build_object('invoice_no', p_invoice->>'invoice_no', 'grand_total', v_final_grand_total));

    -- Recalculate alerts
    PERFORM generate_inventory_alerts();

    RETURN v_result;
END;
$$;

