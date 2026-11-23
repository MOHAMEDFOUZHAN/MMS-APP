-- ====================================================================
-- 17_update_consumption_rpc_lot.sql
-- Update record_tea_consumption and update_tea_consumption to store lot_no
-- ====================================================================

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

    -- Verify idempotency if key provided
    v_idempotency_key := TRIM(COALESCE(p_entry->>'idempotency_key', ''));
    IF v_idempotency_key != '' THEN
        SELECT response INTO v_result
        FROM public.idempotency_keys
        WHERE idempotency_key = v_idempotency_key AND status = 'completed';
        
        IF v_result IS NOT NULL THEN
            RETURN v_result;
        END IF;
    END IF;

    -- Calculate total received and returned for this material strictly in Tea department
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

    -- Calculate total already consumed in Tea
    SELECT COALESCE(SUM(consumed_qty), 0)
    INTO v_total_consumed
    FROM public.tea_consumption_ledger
    WHERE TRIM(material_code) = v_code;

    -- Authoritative available Tea balance: Received - Returned - Consumed
    v_available := (v_total_rcvd - v_total_ret - v_total_consumed);

    IF v_available <= 0.0001 THEN
        RAISE EXCEPTION 'Material % has zero available balance in Tea department (Transferred: %, Consumed: %, Returned: %).',
            v_code, v_total_rcvd, v_total_consumed, v_total_ret;
    END IF;

    IF v_consumed > (v_available + 0.0001) THEN
        RAISE EXCEPTION 'Insufficient Tea balance for material %. Requested: %, Available: %',
            v_code, v_consumed, v_available;
    END IF;

    v_desc := TRIM(COALESCE(p_entry->>'description', ''));
    v_unit := TRIM(COALESCE(p_entry->>'unit', p_entry->>'units', 'kg'));
    v_taken := COALESCE((p_entry->>'taken_qty')::NUMERIC, v_available);
    v_balance := COALESCE((p_entry->>'balance_qty')::NUMERIC, (v_available - v_consumed));
    v_operator := TRIM(COALESCE(p_entry->>'operator_name', 'Tea Operator'));
    v_shift := TRIM(COALESCE(p_entry->>'shift', 'Day Shift'));
    v_notes := TRIM(COALESCE(p_entry->>'notes', ''));
    v_status := TRIM(COALESCE(p_entry->>'status', 'CLOSED'));
    
    IF p_entry->>'date' IS NOT NULL AND TRIM(p_entry->>'date') != '' THEN
        v_date := (p_entry->>'date')::DATE;
    ELSE
        v_date := CURRENT_DATE;
    END IF;

    -- Lot Number: fallback to Day of Year format (DDD) if empty
    v_lot_no := TRIM(COALESCE(p_entry->>'lot_no', ''));
    IF v_lot_no = '' THEN
        v_lot_no := TO_CHAR(v_date, 'DDD');
    END IF;

    -- Insert into tea_consumption_ledger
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
        lot_no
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
        v_lot_no
    )
    RETURNING id INTO v_new_id;

    -- Select inserted record as JSONB
    SELECT to_jsonb(r) INTO v_result
    FROM public.tea_consumption_ledger r
    WHERE id = v_new_id;

    -- Store idempotency if key was provided
    IF v_idempotency_key != '' THEN
        INSERT INTO public.idempotency_keys (idempotency_key, operation_type, response, status, created_at)
        VALUES (v_idempotency_key, 'tea_consumption_record', v_result, 'completed', NOW())
        ON CONFLICT (idempotency_key) DO UPDATE 
        SET response = v_result, status = 'completed';
    END IF;

    RETURN v_result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.update_tea_consumption(p_id bigint, p_entry jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
DECLARE
    v_old_entry RECORD;
    v_code TEXT;
    v_new_consumed NUMERIC(15, 3);
    v_new_taken NUMERIC(15, 3);
    v_new_balance NUMERIC(15, 3);
    v_operator TEXT;
    v_shift TEXT;
    v_notes TEXT;
    v_status TEXT;
    v_lot_no TEXT;
    
    v_total_rcvd NUMERIC(15, 3) := 0;
    v_total_ret NUMERIC(15, 3) := 0;
    v_other_consumed NUMERIC(15, 3) := 0;
    v_available NUMERIC(15, 3) := 0;
    v_result JSONB;
BEGIN
    SELECT * INTO v_old_entry 
    FROM public.tea_consumption_ledger 
    WHERE id = p_id 
    FOR UPDATE;

    IF v_old_entry IS NULL THEN
        RAISE EXCEPTION 'Tea consumption entry #% not found.', p_id;
    END IF;

    v_code := v_old_entry.material_code;
    v_new_consumed := (p_entry->>'consumed_qty')::NUMERIC;
    IF v_new_consumed IS NULL OR v_new_consumed < 0 THEN
        RAISE EXCEPTION 'Consumed quantity cannot be negative.';
    END IF;

    -- Calculate total received and returned for this material in Tea
    SELECT 
        COALESCE(SUM(outward), 0),
        COALESCE(SUM(return_units), 0)
    INTO v_total_rcvd, v_total_ret
    FROM public.transfers
    WHERE TRIM(code) = v_code 
      AND UPPER(TRIM(COALESCE(department, ''))) = 'TEA';

    -- Total consumed by other entries (excluding this record)
    SELECT COALESCE(SUM(consumed_qty), 0)
    INTO v_other_consumed
    FROM public.tea_consumption_ledger
    WHERE TRIM(material_code) = v_code AND id != p_id;

    v_available := (v_total_rcvd - v_total_ret - v_other_consumed);

    IF v_new_consumed > (v_available + 0.0001) THEN
        RAISE EXCEPTION 'Updated consumption (%) exceeds available Tea balance (%).',
            v_new_consumed, v_available;
    END IF;

    v_new_taken := COALESCE((p_entry->>'taken_qty')::NUMERIC, v_old_entry.taken_qty);
    v_new_balance := COALESCE((p_entry->>'balance_qty')::NUMERIC, (v_new_taken - v_new_consumed));
    v_operator := TRIM(COALESCE(p_entry->>'operator_name', v_old_entry.operator_name));
    v_shift := TRIM(COALESCE(p_entry->>'shift', v_old_entry.shift));
    v_status := TRIM(COALESCE(p_entry->>'status', v_old_entry.status));
    v_notes := TRIM(COALESCE(p_entry->>'notes', v_old_entry.notes));
    v_lot_no := TRIM(COALESCE(p_entry->>'lot_no', v_old_entry.lot_no, ''));

    UPDATE public.tea_consumption_ledger
    SET taken_qty = v_new_taken,
        balance_qty = v_new_balance,
        consumed_qty = v_new_consumed,
        operator_name = v_operator,
        shift = v_shift,
        status = v_status,
        notes = v_notes,
        lot_no = v_lot_no,
        updated_at = NOW()
    WHERE id = p_id;

    SELECT to_jsonb(r) INTO v_result
    FROM public.tea_consumption_ledger r
    WHERE id = p_id;

    RETURN v_result;
END;
$function$;

