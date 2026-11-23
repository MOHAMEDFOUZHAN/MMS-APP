-- ============================================================================
-- BENCHMARK MMS — Migration 12: Material Line-Item Brand
-- Moves brand support from invoice header to individual material line items
-- (invoice_items), enabling multiple materials with different brands per invoice.
-- ============================================================================

-- 1. Ensure brand column exists on invoice_items
ALTER TABLE invoice_items
  ADD COLUMN IF NOT EXISTS brand TEXT;

CREATE INDEX IF NOT EXISTS idx_invoice_items_brand ON invoice_items(brand);

-- 2. Ensure invoices has brand column if not already present (backward compatibility)
ALTER TABLE invoices
  ADD COLUMN IF NOT EXISTS brand TEXT;

-- 3. Update trg_invoice_items_normalize to standardize brand
CREATE OR REPLACE FUNCTION trg_invoice_items_normalize()
RETURNS TRIGGER AS $$
BEGIN
    NEW.material := normalize_code(NEW.material);
    NEW.unit := normalize_business_text(NEW.unit);
    IF NEW.lot_no IS NOT NULL THEN
        NEW.lot_no := normalize_business_text(NEW.lot_no);
    END IF;
    IF NEW.hsn_sac IS NOT NULL THEN
        NEW.hsn_sac := normalize_business_text(NEW.hsn_sac);
    END IF;
    IF NEW.grade IS NOT NULL THEN
        NEW.grade := normalize_business_text(NEW.grade);
    END IF;
    IF NEW.brand IS NOT NULL THEN
        NEW.brand := normalize_business_text(NEW.brand);
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_normalize_invoice_items ON invoice_items;
CREATE TRIGGER trg_normalize_invoice_items
BEFORE INSERT OR UPDATE ON invoice_items
FOR EACH ROW EXECUTE FUNCTION trg_invoice_items_normalize();

-- 4. Update create_purchase to extract brand from items and insert into invoice_items
CREATE OR REPLACE FUNCTION public.create_purchase(
    p_invoice jsonb,
    p_items jsonb,
    p_idempotency_key text DEFAULT NULL::text
) RETURNS jsonb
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
        v_gross_amount := ROUND((v_qty * v_unit_price)::NUMERIC, 2);
        v_discount_amount := ROUND((v_gross_amount * (v_disc_pct / 100.0))::NUMERIC, 2);
        v_net_amount := v_gross_amount - v_discount_amount;
        v_item_gst := ROUND((v_net_amount * (v_gst_pct / 100.0))::NUMERIC, 2);
        v_item_igst := ROUND((v_net_amount * (v_igst_pct / 100.0))::NUMERIC, 2);
        v_item_total := v_net_amount + v_item_gst + v_item_igst;

        v_calc_subtotal := v_calc_subtotal + v_net_amount;
        v_calc_gst_total := v_calc_gst_total + v_item_gst;
        v_calc_igst_total := v_calc_igst_total + v_item_igst;

        -- Insert line item with both lot_no, batch_no, grade and brand
        INSERT INTO invoice_items (
            invoice_id, material, quantity, unit, unit_price,
            discount_percentage, gst_percentage, igst_percentage,
            item_subtotal, item_gst_value, item_igst_value, item_total,
            lot_no, batch_no, hsn_sac, grade, brand
        ) VALUES (
            v_invoice_id, v_mat_code, v_qty, v_unit, v_unit_price,
            v_disc_pct, v_gst_pct, v_igst_pct,
            v_net_amount, v_item_gst, v_item_igst, v_item_total,
            v_lot_no, v_lot_no, v_hsn_sac, v_grade, v_brand
        );

        -- Check Material Master existence by code
        SELECT id INTO v_mat_id 
        FROM materials 
        WHERE LOWER(material_code) = LOWER(v_mat_code) 
        FOR UPDATE;

        IF v_mat_id IS NOT NULL THEN
            -- Existing material: update stock and lot_no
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
                lot_no, reorder_level, hsn_sac, grade, last_updated
            ) VALUES (
                v_mat_code, v_mat_name, v_category, 0.000,
                v_qty, v_unit, v_unit_price, v_p_date, v_e_date,
                v_lot_no, v_reorder_level, v_hsn_sac, v_grade, CURRENT_TIMESTAMP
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
$function$;

-- 5. Update update_purchase to extract brand from items and insert into invoice_items
CREATE OR REPLACE FUNCTION public.update_purchase(
    p_invoice_id bigint,
    p_invoice jsonb,
    p_items jsonb
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
AS $function$
DECLARE
    v_old_item RECORD;
    v_item RECORD;
    v_calc_subtotal NUMERIC(15, 2) := 0;
    v_calc_gst_total NUMERIC(15, 2) := 0;
    v_calc_igst_total NUMERIC(15, 2) := 0;
    v_final_grand_total NUMERIC(15, 2) := 0;
    v_final_total NUMERIC(15, 2) := 0;
    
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
    v_reorder_level NUMERIC(15, 3);
    v_p_date DATE;
    v_e_date DATE;
    v_inv_date DATE;
    
    v_gross_amount NUMERIC(15, 2);
    v_discount_amount NUMERIC(15, 2);
    v_net_amount NUMERIC(15, 2);
    v_item_gst NUMERIC(15, 2);
    v_item_igst NUMERIC(15, 2);
    v_item_total NUMERIC(15, 2);
    v_result JSONB;
BEGIN
    -- 1. Ensure invoice exists
    IF NOT EXISTS (SELECT 1 FROM invoices WHERE id = p_invoice_id FOR UPDATE) THEN
        RAISE EXCEPTION 'Invoice with ID % not found', p_invoice_id;
    END IF;

    v_inv_date := (p_invoice->>'date')::DATE;

    -- 2. Reverse previous invoice line items stock impact
    FOR v_old_item IN SELECT material, quantity FROM invoice_items WHERE invoice_id = p_invoice_id
    LOOP
        UPDATE materials
        SET quantity = GREATEST(0, quantity - v_old_item.quantity),
            last_updated = CURRENT_TIMESTAMP
        WHERE material_code = v_old_item.material;
    END LOOP;

    -- 3. Delete old material_lots created by this invoice
    DELETE FROM material_lots WHERE invoice_id = p_invoice_id;
    DELETE FROM invoice_items WHERE invoice_id = p_invoice_id;

    -- 4. Update Invoice Header
    UPDATE invoices
    SET purchase_id = COALESCE(p_invoice->>'purchase_id', purchase_id),
        date = v_inv_date,
        vendor = COALESCE(p_invoice->>'vendor', vendor),
        brand = COALESCE(p_invoice->>'brand', brand),
        no_of_items = COALESCE((p_invoice->>'no_of_items')::INT, jsonb_array_length(p_items)),
        cgst_percent = COALESCE((p_invoice->>'cgst_percent')::NUMERIC, 0),
        sgst_percent = COALESCE((p_invoice->>'sgst_percent')::NUMERIC, 0),
        round_off_value = COALESCE((p_invoice->>'round_off_value')::NUMERIC, 0),
        payment_status = COALESCE(p_invoice->>'payment_status', 'Pending'),
        remarks = p_invoice->>'remarks'
    WHERE id = p_invoice_id;

    -- 5. Insert new line items & apply new stock quantities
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

        v_gross_amount := ROUND((v_qty * v_unit_price)::NUMERIC, 2);
        v_discount_amount := ROUND((v_gross_amount * (v_disc_pct / 100.0))::NUMERIC, 2);
        v_net_amount := v_gross_amount - v_discount_amount;
        v_item_gst := ROUND((v_net_amount * (v_gst_pct / 100.0))::NUMERIC, 2);
        v_item_igst := ROUND((v_net_amount * (v_igst_pct / 100.0))::NUMERIC, 2);
        v_item_total := v_net_amount + v_item_gst + v_item_igst;

        v_calc_subtotal := v_calc_subtotal + v_net_amount;
        v_calc_gst_total := v_calc_gst_total + v_item_gst;
        v_calc_igst_total := v_calc_igst_total + v_item_igst;

        INSERT INTO invoice_items (
            invoice_id, material, quantity, unit, unit_price,
            discount_percentage, gst_percentage, igst_percentage,
            item_subtotal, item_gst_value, item_igst_value, item_total,
            lot_no, batch_no, hsn_sac, grade, brand
        ) VALUES (
            p_invoice_id, v_mat_code, v_qty, v_unit, v_unit_price,
            v_disc_pct, v_gst_pct, v_igst_pct,
            v_net_amount, v_item_gst, v_item_igst, v_item_total,
            v_lot_no, v_lot_no, v_hsn_sac, v_grade, v_brand
        );

        -- Update or insert Material Master row
        SELECT id INTO v_mat_id
        FROM materials 
        WHERE LOWER(material_code) = LOWER(v_mat_code)
        FOR UPDATE;

        IF v_mat_id IS NOT NULL THEN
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
                last_updated = CURRENT_TIMESTAMP
            WHERE id = v_mat_id;
        ELSE
            INSERT INTO materials (
                material_code, description, category, opening_stock,
                quantity, unit, unit_price, purchase_date, expiry_date,
                lot_no, reorder_level, hsn_sac, grade, last_updated
            ) VALUES (
                v_mat_code, v_mat_name, v_category, 0.000,
                v_qty, v_unit, v_unit_price, v_p_date, v_e_date,
                v_lot_no, v_reorder_level, v_hsn_sac, v_grade, CURRENT_TIMESTAMP
            ) RETURNING id INTO v_mat_id;
        END IF;

        -- Record lot in material_lots
        INSERT INTO material_lots (
            material_id, material_code, lot_no, lot_date,
            initial_quantity, available_quantity, uom, invoice_id
        ) VALUES (
            v_mat_id, v_mat_code, v_lot_no, v_p_date,
            v_qty, v_qty, v_unit, p_invoice_id
        );
    END LOOP;

    v_final_grand_total := ROUND(v_calc_subtotal + v_calc_gst_total + v_calc_igst_total, 2);
    v_final_total := v_final_grand_total + COALESCE((p_invoice->>'round_off_value')::NUMERIC, 0);

    UPDATE invoices
    SET total_excl_tax = v_calc_subtotal,
        total_gst = v_calc_gst_total,
        total_igst = v_calc_igst_total,
        grand_total = v_final_grand_total,
        final_total = v_final_total
    WHERE id = p_invoice_id;

    v_result := jsonb_build_object(
        'success', true,
        'invoice_id', p_invoice_id,
        'subtotal', v_calc_subtotal,
        'total_gst', v_calc_gst_total,
        'total_igst', v_calc_igst_total,
        'grand_total', v_final_grand_total,
        'final_total', v_final_total
    );

    -- Audit log
    INSERT INTO audit_logs (user_id, operation, module, record_id, details)
    VALUES (auth.uid(), 'UPDATE', 'invoices', p_invoice_id::TEXT, v_result);

    PERFORM generate_inventory_alerts();

    RETURN v_result;
END;
$function$;
