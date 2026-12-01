-- Migration 22: CTC Single Lot 335 Consolidation & Automatic Daily Lot Sync


CREATE OR REPLACE FUNCTION public.get_tea_material_fifo_lots(p_material_code text)
 RETURNS TABLE(transfer_id bigint, lot_no text, received_date date, received_at timestamp with time zone, transferred_qty numeric, consumed_qty numeric, available_qty numeric, uom text, vendor_name text, is_oldest_fifo boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
BEGIN
    IF TRIM(p_material_code) = 'CTC-BULK' OR TRIM(p_material_code) = 'CTC' THEN
        RETURN QUERY
        SELECT 
            ml.id AS transfer_id,
            COALESCE(NULLIF(TRIM(ml.lot_no), ''), TO_CHAR(COALESCE(ml.lot_date, CURRENT_DATE), 'DDD')) AS lot_no,
            COALESCE(ml.lot_date, ml.created_at::date) AS received_date,
            COALESCE(ml.received_at, ml.created_at) AS received_at,
            ROUND(COALESCE(ml.initial_quantity, 0)::NUMERIC, 3) AS transferred_qty,
            ROUND(GREATEST(0, COALESCE(ml.initial_quantity, 0) - COALESCE(ml.available_quantity, 0))::NUMERIC, 3) AS consumed_qty,
            ROUND(COALESCE(ml.available_quantity, 0)::NUMERIC, 3) AS available_qty,
            COALESCE(ml.uom, 'KG') AS uom,
            'Various Estates (CTC Bulk Pool)'::TEXT AS vendor_name,
            (ROW_NUMBER() OVER (ORDER BY COALESCE(ml.lot_date, ml.created_at::date) ASC, ml.id ASC) = 1) AS is_oldest_fifo
        FROM public.material_lots ml
        WHERE ml.material_code = 'CTC-BULK'
          AND ml.available_quantity > 0.0001
        ORDER BY COALESCE(ml.lot_date, ml.created_at::date) ASC, ml.id ASC;
    ELSE
        RETURN QUERY
        WITH rcvd AS (
            SELECT 
                t.id,
                COALESCE(NULLIF(TRIM(t.lot_no), ''), 'LOT-' || TO_CHAR(t.date, 'DDD')) as lot,
                t.date as r_date,
                t.created_at as r_created_at,
                (t.outward - t.return_units) as net_in,
                COALESCE(t.units, 'kg') as unit_val,
                public.get_material_vendor(p_material_code, '') as vendor_name,
                ROW_NUMBER() OVER (ORDER BY t.date ASC, t.created_at ASC, t.id ASC) as fifo_rank
            FROM public.transfers t
            WHERE UPPER(TRIM(COALESCE(t.department, ''))) = 'TEA'
              AND TRIM(t.code) = TRIM(p_material_code)
              AND (t.outward - t.return_units) > 0.0001
        ),
        consumed_by_lot AS (
            SELECT 
                COALESCE(NULLIF(TRIM(c.lot_no), ''), 'LOT-' || TO_CHAR(c.date, 'DDD')) as lot,
                COALESCE(SUM(c.consumed_qty), 0) as tot_cons
            FROM public.tea_consumption_ledger c
            WHERE TRIM(c.material_code) = TRIM(p_material_code)
            GROUP BY 1
        )
        SELECT 
            r.id as transfer_id,
            r.lot as lot_no,
            r.r_date as received_date,
            r.r_created_at as received_at,
            ROUND(r.net_in::NUMERIC, 3) as transferred_qty,
            ROUND(COALESCE(cl.tot_cons, 0)::NUMERIC, 3) as consumed_qty,
            ROUND(GREATEST(0, r.net_in - COALESCE(cl.tot_cons, 0))::NUMERIC, 3) as available_qty,
            r.unit_val as uom,
            public.get_material_vendor(p_material_code, '') as vendor_name,
            (r.fifo_rank = 1) as is_oldest_fifo
        FROM rcvd r
        LEFT JOIN consumed_by_lot cl ON cl.lot = r.lot
        ORDER BY r.r_date ASC, r.r_created_at ASC, r.id ASC;
    END IF;
END;
$function$;


CREATE OR REPLACE FUNCTION public.create_purchase(p_invoice jsonb, p_items jsonb, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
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
        v_lot_no := COALESCE(NULLIF(TRIM(v_item.lot_no), ''), LPAD(EXTRACT(DOY FROM COALESCE(v_inv_date, CURRENT_DATE))::TEXT, 3, '0'));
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
$function$
;

CREATE OR REPLACE FUNCTION public.create_transfer(p_transfer jsonb, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
DECLARE
    v_idempotency_key TEXT;
    v_cached_response JSONB;
    v_transfer_id BIGINT;
    v_code TEXT;
    v_desc TEXT;
    v_dept TEXT;
    v_person TEXT;
    v_units TEXT;
    v_date DATE;
    v_created_at TIMESTAMP WITH TIME ZONE;
    v_outward NUMERIC(15, 3);
    v_return_units NUMERIC(15, 3);
    v_net_change NUMERIC(15, 3);
    
    v_current_stock NUMERIC(15, 3);
    v_total_lot_stock NUMERIC(15, 3);
    v_remaining_balance NUMERIC(15, 3);
    v_mat_id BIGINT;
    v_mat_category TEXT;
    
    v_needed NUMERIC(15, 3);
    v_lot RECORD;
    v_take NUMERIC(15, 3);
    v_lots_allocated TEXT := '';
    v_return_lot_id BIGINT;
    v_result JSONB;
BEGIN
    v_idempotency_key := COALESCE(p_idempotency_key, p_transfer->>'idempotency_key');

    -- Idempotency check
    IF v_idempotency_key IS NOT NULL AND TRIM(v_idempotency_key) != '' THEN
        SELECT response INTO v_cached_response 
        FROM public.idempotency_keys 
        WHERE idempotency_key = v_idempotency_key AND status = 'completed';

        IF v_cached_response IS NOT NULL THEN
            RETURN v_cached_response;
        END IF;
    END IF;

    v_code := TRIM(p_transfer->>'code');
    IF v_code IS NULL OR v_code = '' THEN
        RAISE EXCEPTION 'Material code is required.';
    END IF;

    -- Lookup material in materials table
    SELECT id, description, quantity, unit, category 
    INTO v_mat_id, v_desc, v_current_stock, v_units, v_mat_category
    FROM public.materials 
    WHERE material_code = v_code 
    FOR UPDATE;

    IF v_mat_id IS NULL THEN
        RAISE EXCEPTION 'Material code "%" not found in Material Master.', v_code;
    END IF;

    v_dept := TRIM(COALESCE(p_transfer->>'department', ''));
    v_person := TRIM(COALESCE(p_transfer->>'person', ''));
    v_units := COALESCE(NULLIF(TRIM(p_transfer->>'units'), ''), v_units, 'kg');
    
    IF p_transfer->>'date' IS NOT NULL AND TRIM(p_transfer->>'date') != '' THEN
        v_date := (p_transfer->>'date')::DATE;
    ELSE
        v_date := CURRENT_DATE;
    END IF;

    v_created_at := CURRENT_TIMESTAMP;

    v_outward := ROUND(COALESCE((p_transfer->>'outward')::NUMERIC, 0), 3);
    v_return_units := ROUND(COALESCE((p_transfer->>'return_units')::NUMERIC, 0), 3);

    IF v_outward < 0 THEN
        RAISE EXCEPTION 'Outward quantity cannot be negative.';
    END IF;
    IF v_return_units < 0 THEN
        RAISE EXCEPTION 'Return quantity cannot be negative.';
    END IF;
    IF v_outward = 0 AND v_return_units = 0 THEN
        RAISE EXCEPTION 'Either Outward Quantity or Return Quantity must be greater than zero.';
    END IF;

    -- Backend Permission Checks
    IF public.is_tea_user() AND v_outward > 0 THEN
        RAISE EXCEPTION 'Access Denied: Tea users cannot create outward transfers. Only Admin can transfer materials to departments.';
    END IF;
    IF public.is_chocolate_user() THEN
        RAISE EXCEPTION 'Access Denied: Chocolate users cannot create or modify transfer records.';
    END IF;

    -- Backend Return Ceiling Validation for Tea department
    IF v_return_units > 0 AND UPPER(TRIM(v_dept)) = 'TEA' THEN
        DECLARE
            v_tea_rcvd NUMERIC(15, 3) := 0;
            v_tea_ret NUMERIC(15, 3) := 0;
            v_tea_con NUMERIC(15, 3) := 0;
            v_tea_avail NUMERIC(15, 3) := 0;
        BEGIN
            SELECT COALESCE(SUM(outward), 0), COALESCE(SUM(return_units), 0)
            INTO v_tea_rcvd, v_tea_ret
            FROM public.transfers
            WHERE TRIM(code) = v_code AND UPPER(TRIM(COALESCE(department, ''))) = 'TEA';

            SELECT COALESCE(SUM(consumed_qty), 0)
            INTO v_tea_con
            FROM public.tea_consumption_ledger
            WHERE TRIM(material_code) = v_code;

            v_tea_avail := v_tea_rcvd - v_tea_ret - v_tea_con;

            IF v_return_units > (v_tea_avail + 0.0001) THEN
                RAISE EXCEPTION 'Cannot return % %. Current Tea available balance is only % %.',
                    v_return_units, v_units, GREATEST(0, v_tea_avail), v_units;
            END IF;
        END;
    END IF;

    -- Calculate total active stock in lots
    SELECT COALESCE(SUM(available_quantity), 0) INTO v_total_lot_stock
    FROM public.material_lots
    WHERE material_code = v_code AND available_quantity > 0;

    -- Outward validation
    IF v_outward > 0 AND v_outward > v_total_lot_stock THEN
        RAISE EXCEPTION 'Insufficient stock in active lots. Requested outward: %, Total available: %',
            v_outward, v_total_lot_stock;
    END IF;

    v_net_change := v_return_units - v_outward;
    v_remaining_balance := v_current_stock + v_net_change;

    IF v_remaining_balance < 0 THEN
        RAISE EXCEPTION 'Transfer would result in negative material stock balance (% + % = %).',
            v_current_stock, v_net_change, v_remaining_balance;
    END IF;

    -- Update Material Master stock
    UPDATE public.materials
    SET quantity = v_remaining_balance,
        last_updated = v_created_at
    WHERE id = v_mat_id;

    -- Insert record into transfers table (including category)
    INSERT INTO public.transfers (
        date, code, description, outward, return_units, units, department, person, availability, created_at, category
    ) VALUES (
        v_date, v_code, v_desc, v_outward, v_return_units, v_units, v_dept, v_person, v_remaining_balance, v_created_at, v_mat_category
    ) RETURNING id INTO v_transfer_id;

    -- FIFO Lot Deductions
    IF v_outward > 0 THEN
        v_needed := v_outward;
        FOR v_lot IN 
            SELECT id, lot_no, available_quantity 
            FROM public.material_lots 
            WHERE material_code = v_code AND available_quantity > 0 
            ORDER BY COALESCE(lot_date, created_at::date) ASC, id ASC 
            FOR UPDATE 
        LOOP
            EXIT WHEN v_needed <= 0;
            v_take := LEAST(v_lot.available_quantity, v_needed);

            UPDATE public.material_lots
            SET available_quantity = available_quantity - v_take
            WHERE id = v_lot.id;

            INSERT INTO public.transfer_lot_allocations (
                transfer_id, lot_id, lot_no, quantity
            ) VALUES (
                v_transfer_id, v_lot.id, v_lot.lot_no, v_take
            );

            IF v_lots_allocated = '' THEN
                v_lots_allocated := v_lot.lot_no;
            ELSE
                v_lots_allocated := v_lots_allocated || ', ' || v_lot.lot_no;
            END IF;

            v_needed := v_needed - v_take;
        END LOOP;

        IF v_needed > 0 THEN
            RAISE EXCEPTION 'FIFO lot deduction failure: % could not be allocated across lots.', v_needed;
        END IF;

        UPDATE public.transfers 
        SET lot_no = v_lots_allocated 
        WHERE id = v_transfer_id;
    END IF;

    -- Traceable Return Lot Restocking: create dedicated return lot for Admin inventory
    IF v_return_units > 0 THEN
        INSERT INTO public.material_lots (
            material_id, material_code, lot_no, lot_date, initial_quantity, available_quantity, uom, created_at, received_at, grade
        ) VALUES (
            v_mat_id, v_code, 'RET-T' || v_transfer_id, v_date, v_return_units, v_return_units, v_units, v_created_at, v_created_at, 'RETURN'
        ) RETURNING id INTO v_return_lot_id;

        INSERT INTO public.transfer_lot_allocations (
            transfer_id, lot_id, lot_no, quantity, created_at
        ) VALUES (
            v_transfer_id, v_return_lot_id, 'RET-T' || v_transfer_id, -v_return_units, v_created_at
        );

        IF v_lots_allocated = '' THEN
            v_lots_allocated := 'RET-T' || v_transfer_id;
        ELSE
            v_lots_allocated := v_lots_allocated || ', RET-T' || v_transfer_id;
        END IF;

        UPDATE public.transfers
        SET lot_no = v_lots_allocated
        WHERE id = v_transfer_id;
    END IF;

    -- Auto-pool outward CTC transfers to TEA into CTC-BULK (adding/updating daily lot)
    IF v_outward > 0 AND UPPER(TRIM(v_dept)) = 'TEA' AND v_code != 'CTC-BULK'
       AND public.is_ctc_material(v_code, COALESCE(v_desc, '')) = TRUE THEN
        DECLARE
            v_pool_id BIGINT;
            v_pool_before NUMERIC(15, 3);
            v_pool_lot TEXT;
            v_pool_lot_id BIGINT;
        BEGIN
            v_pool_lot := COALESCE(
                NULLIF(TRIM(SPLIT_PART(v_lots_allocated, ',', 1)), ''),
                LPAD(EXTRACT(DOY FROM v_date)::TEXT, 3, '0')
            );
            SELECT id, COALESCE(quantity, 0) INTO v_pool_id, v_pool_before
            FROM public.materials
            WHERE material_code = 'CTC-BULK'
            FOR UPDATE;

            IF v_pool_id IS NOT NULL THEN
                UPDATE public.materials
                SET quantity = quantity + v_outward,
                    lot_no = v_pool_lot,
                    purchase_date = v_date,
                    last_updated = v_created_at
                WHERE id = v_pool_id;

                SELECT id INTO v_pool_lot_id
                FROM public.material_lots
                WHERE material_code = 'CTC-BULK' AND lot_no = v_pool_lot AND lot_date = v_date
                LIMIT 1
                FOR UPDATE;

                IF v_pool_lot_id IS NOT NULL THEN
                    UPDATE public.material_lots
                    SET initial_quantity = initial_quantity + v_outward,
                        available_quantity = available_quantity + v_outward
                    WHERE id = v_pool_lot_id;
                ELSE
                    INSERT INTO public.material_lots (
                        material_id, material_code, lot_no, lot_date,
                        initial_quantity, available_quantity, uom, grade, created_at, received_at
                    ) VALUES (
                        v_pool_id, 'CTC-BULK', v_pool_lot, v_date,
                        v_outward, v_outward, 'KG', 'STANDARD', v_created_at, v_created_at
                    );
                END IF;

                INSERT INTO public.stock_adjustments (
                    material_code, operation, amount, reason, before_qty, after_qty, adjusted_by
                ) VALUES (
                    'CTC-BULK', 'add', v_outward,
                    'Auto-pooled CTC transfer from ' || v_code || ' into Lot ' || v_pool_lot,
                    v_pool_before, v_pool_before + v_outward, COALESCE(NULLIF(v_person, ''), 'System')
                );
            END IF;
        END;
    END IF;

    v_result := jsonb_build_object(
        'success', TRUE,
        'transfer_id', v_transfer_id,
        'code', v_code,
        'description', v_desc,
        'department', v_dept,
        'person', v_person,
        'outward', v_outward,
        'return_units', v_return_units,
        'net_change', v_net_change,
        'available_balance', v_remaining_balance,
        'lots_allocated', v_lots_allocated,
        'message', 'Transfer recorded successfully'
    );

    IF v_idempotency_key IS NOT NULL AND TRIM(v_idempotency_key) != '' THEN
        INSERT INTO public.idempotency_keys (idempotency_key, operation_type, response, status, created_at)
        VALUES (v_idempotency_key, 'transfer_create', v_result, 'completed', CURRENT_TIMESTAMP)
        ON CONFLICT (idempotency_key) DO UPDATE
        SET response = v_result, status = 'completed';
    END IF;

    RETURN v_result;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.record_tea_consumption(p_entry jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
DECLARE
    v_code TEXT;
    v_desc TEXT;
    v_unit TEXT;
    v_consumed NUMERIC(15, 3);
    v_taken NUMERIC(15, 3);
    v_balance NUMERIC(15, 3);
    v_operator TEXT;
    v_shift TEXT;
    v_notes TEXT;
    v_status TEXT;
    v_date DATE;
    v_lot_no TEXT;
    v_idempotency_key TEXT;
    v_is_ctc BOOLEAN := FALSE;
    v_is_driver_powder BOOLEAN := FALSE;
    v_driver_name TEXT := '';
    
    v_total_rcvd NUMERIC(15, 3) := 0;
    v_total_ret NUMERIC(15, 3) := 0;
    v_total_consumed NUMERIC(15, 3) := 0;
    v_available NUMERIC(15, 3) := 0;
    
    v_new_id BIGINT;
    v_result JSONB;
BEGIN
    v_code := TRIM(COALESCE(p_entry->>'material_code', p_entry->>'code', ''));
    IF v_code = '' THEN
        RAISE EXCEPTION 'Material code is required for consumption.';
    END IF;

    v_consumed := (p_entry->>'consumed_qty')::NUMERIC;
    IF v_consumed IS NULL OR v_consumed <= 0 THEN
        RAISE EXCEPTION 'Consumed quantity must be greater than zero.';
    END IF;

    -- Extract driver powder fields
    v_is_driver_powder := COALESCE((p_entry->>'is_driver_powder')::BOOLEAN, FALSE);
    v_driver_name := TRIM(COALESCE(p_entry->>'driver_name', ''));

    -- Verify idempotency
    v_idempotency_key := TRIM(COALESCE(p_entry->>'idempotency_key', ''));
    IF v_idempotency_key != '' THEN
        SELECT response INTO v_result
        FROM public.idempotency_keys
        WHERE idempotency_key = v_idempotency_key AND status = 'completed';
        
        IF v_result IS NOT NULL THEN
            RETURN v_result;
        END IF;
    END IF;

    -- Check if consuming from CTC Bulk pool
    IF v_code = 'CTC-BULK' OR v_code = 'CTC' OR UPPER(TRIM(COALESCE(p_entry->>'description', ''))) LIKE '%CTC TEA (BULK)%' THEN
        v_is_ctc := TRUE;
        v_code := 'CTC-BULK';
        v_desc := 'CTC TEA (BULK)';

        -- Calculate total CTC transferred to Tea using 13,421 baseline + any future transfers
        v_total_rcvd := COALESCE(NULLIF((SELECT mat.opening_stock FROM public.materials mat WHERE mat.material_code = 'CTC-BULK'), 0), 13421.000) +
                        COALESCE((
                            SELECT SUM(tr.outward - COALESCE(tr.return_units, 0))
                            FROM public.transfers tr
                            WHERE UPPER(TRIM(COALESCE(tr.department, ''))) = 'TEA'
                              AND public.is_ctc_material(TRIM(tr.code), TRIM(COALESCE(tr.description, ''))) = TRUE
                              AND tr.created_at > '2026-11-30 18:40:00+00'
                        ), 0);

        -- Calculate total CTC consumed in Tea
        SELECT COALESCE(SUM(c.consumed_qty), 0)
        INTO v_total_consumed
        FROM public.tea_consumption_ledger c
        WHERE (c.material_code = 'CTC-BULK' OR c.tea_type = 'CTC')
          AND c.created_at >= '2026-11-30 00:00:00+00';

        v_available := (v_total_rcvd - v_total_consumed);

        IF v_available <= 0.0001 THEN
            RAISE EXCEPTION 'CTC Bulk Tea has zero available balance in Tea department.';
        END IF;

        IF v_consumed > (v_available + 0.0001) THEN
            RAISE EXCEPTION 'Insufficient CTC Bulk balance. Requested: %, Available: %',
                v_consumed, v_available;
        END IF;

    ELSE
        -- Specific Non-CTC material
        v_desc := TRIM(COALESCE(p_entry->>'description', ''));

        SELECT 
            COALESCE(SUM(outward), 0),
            COALESCE(SUM(return_units), 0)
        INTO v_total_rcvd, v_total_ret
        FROM public.transfers
        WHERE TRIM(code) = v_code 
          AND UPPER(TRIM(COALESCE(department, ''))) = 'TEA';

        IF v_total_rcvd <= 0.0001 THEN
            RAISE EXCEPTION 'Material % has not been transferred to Tea department.', v_code;
        END IF;

        SELECT COALESCE(SUM(consumed_qty), 0)
        INTO v_total_consumed
        FROM public.tea_consumption_ledger
        WHERE TRIM(material_code) = v_code;

        v_available := (v_total_rcvd - v_total_ret - v_total_consumed);

        IF v_available <= 0.0001 THEN
            RAISE EXCEPTION 'Material % has zero available balance in Tea department.', v_code;
        END IF;

        IF v_consumed > (v_available + 0.0001) THEN
            RAISE EXCEPTION 'Insufficient balance for material %. Requested: %, Available: %',
                v_code, v_consumed, v_available;
        END IF;
    END IF;

    v_unit := TRIM(COALESCE(p_entry->>'unit', p_entry->>'units', 'kg'));
    v_taken := COALESCE((p_entry->>'taken_qty')::NUMERIC, v_available);
    v_balance := (v_available - v_consumed);
    v_operator := TRIM(COALESCE(p_entry->>'operator_name', 'Tea Operator'));
    v_shift := TRIM(COALESCE(p_entry->>'shift', 'Day Shift'));
    v_notes := TRIM(COALESCE(p_entry->>'notes', ''));
    v_status := TRIM(COALESCE(p_entry->>'status', 'CLOSED'));
    
    IF p_entry->>'date' IS NOT NULL AND TRIM(p_entry->>'date') != '' THEN
        v_date := (p_entry->>'date')::DATE;
    ELSE
        v_date := CURRENT_DATE;
    END IF;

    v_lot_no := TRIM(COALESCE(p_entry->>'lot_no', ''));
    IF v_lot_no = '' THEN
        v_lot_no := TO_CHAR(v_date, 'DDD');
    END IF;

    INSERT INTO public.tea_consumption_ledger (
        date,
        created_at,
        updated_at,
        material_code,
        description,
        category,
        department,
        unit,
        taken_qty,
        balance_qty,
        consumed_qty,
        operator_name,
        shift,
        status,
        notes,
        lot_no,
        tea_type,
        is_driver_powder,
        driver_name
    ) VALUES (
        v_date,
        NOW(),
        NOW(),
        v_code,
        v_desc,
        'TEA',
        'TEA',
        v_unit,
        v_taken,
        v_balance,
        v_consumed,
        v_operator,
        v_shift,
        v_status,
        v_notes,
        v_lot_no,
        CASE WHEN v_is_ctc THEN 'CTC' ELSE NULL END,
        v_is_driver_powder,
        v_driver_name
    )
    RETURNING id INTO v_new_id;

    -- Also keep materials.quantity and material_lots for CTC-BULK in sync
    IF v_is_ctc THEN
        UPDATE public.materials
        SET quantity = v_balance,
            last_updated = NOW()
        WHERE material_code = 'CTC-BULK';

        DECLARE
            v_lot_rem NUMERIC(15, 3) := v_consumed;
            v_ml RECORD;
            v_take_lot NUMERIC(15, 3);
        BEGIN
            -- Prefer matching lot_no first if active, otherwise FIFO oldest lot_date first
            FOR v_ml IN
                SELECT id, available_quantity
                FROM public.material_lots
                WHERE material_code = 'CTC-BULK' AND available_quantity > 0
                ORDER BY (CASE WHEN lot_no = v_lot_no THEN 0 ELSE 1 END) ASC,
                         COALESCE(lot_date, created_at::date) ASC,
                         id ASC
                FOR UPDATE
            LOOP
                EXIT WHEN v_lot_rem <= 0;
                v_take_lot := LEAST(v_ml.available_quantity, v_lot_rem);
                UPDATE public.material_lots
                SET available_quantity = available_quantity - v_take_lot
                WHERE id = v_ml.id;
                v_lot_rem := v_lot_rem - v_take_lot;
            END LOOP;
        END;
    END IF;

    SELECT to_jsonb(r) INTO v_result
    FROM public.tea_consumption_ledger r
    WHERE id = v_new_id;

    IF v_idempotency_key != '' THEN
        INSERT INTO public.idempotency_keys (idempotency_key, operation_type, response, status, created_at)
        VALUES (v_idempotency_key, 'tea_consumption_record', v_result, 'completed', NOW())
        ON CONFLICT (idempotency_key) DO UPDATE 
        SET response = v_result, status = 'completed';
    END IF;

    RETURN v_result;
END;
$function$
;
