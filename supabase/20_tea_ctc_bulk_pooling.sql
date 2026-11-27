-- ====================================================================
-- 20_tea_ctc_bulk_pooling.sql
-- Consolidates all individual CTC tea grades (BOP, BP, PD, RD, etc.)
-- into a single consolidated 'CTC-BULK' pool for Tea Department.
-- Non-CTC materials (Green tea, Premixes, Flavours, Spices) remain individual.
-- ====================================================================

-- 1. Helper Function: is_ctc_material
CREATE OR REPLACE FUNCTION public.is_ctc_material(p_code TEXT, p_desc TEXT DEFAULT '')
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_tea_type TEXT;
    v_cat TEXT;
    v_combined TEXT;
BEGIN
    SELECT TRIM(COALESCE(m.tea_type, '')), TRIM(COALESCE(m.category, ''))
    INTO v_tea_type, v_cat
    FROM public.materials m
    WHERE TRIM(m.material_code) = TRIM(p_code);

    IF v_tea_type = 'CTC' THEN
        RETURN TRUE;
    END IF;

    -- If category is not tea, not CTC tea
    IF v_cat != '' AND UPPER(v_cat) NOT LIKE '%TEA%' THEN
        RETURN FALSE;
    END IF;

    v_combined := UPPER(COALESCE(p_desc, '') || ' ' || COALESCE(p_code, ''));

    -- Non-CTC indicators
    IF v_combined ~* '(MONGRA|MASDANA|MASDHANA|GREEN|MATCHA|WHITE TEA|LIME TEA|LEMON TEA|PREMIX|CARDAMOM|GINGER|PEPPER|CLOVE|CINNAMON|ANISE|POWDER)' THEN
        RETURN FALSE;
    END IF;

    -- CTC indicators
    IF v_combined ~* '(BOP|BP|BOPL|BOPS|BOPSM|PD|RD|SRD|PF|PF1|BP1|RD1|OF|ASSAM|CTC|PEKOE|DUST|FANNINGS|BIJLEEJAN|BONPITHA|DOOMNI|HOOKMOL|SHALMARI|SREESIBBARI)' THEN
        RETURN TRUE;
    END IF;

    RETURN FALSE;
END;
$$;

-- 2. Stored Procedure: get_tea_eligible_materials (Consolidates CTC into CTC-BULK)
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
            public.is_ctc_material(TRIM(t.code), MAX(TRIM(t.description))) as m_is_ctc,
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
            public.is_ctc_material(TRIM(c.material_code), MAX(TRIM(c.description))) as m_is_ctc,
            COALESCE(SUM(c.consumed_qty), 0) as total_cons
        FROM public.tea_consumption_ledger c
        WHERE TRIM(COALESCE(c.material_code, '')) != ''
        GROUP BY TRIM(c.material_code)
    ),
    -- CTC Pooled Row
    ctc_pool AS (
        SELECT 
            1 as sort_priority,
            'CTC-BULK'::TEXT as p_code,
            'CTC TEA (BULK)'::TEXT as p_desc,
            'TEA'::TEXT as p_cat,
            'kg'::TEXT as p_unit,
            ROUND(COALESCE(SUM(tt.total_rcvd - tt.total_ret), 0)::NUMERIC, 3) as p_net_transferred,
            ROUND(COALESCE(
                (SELECT SUM(tc.total_cons) FROM tea_consumed tc WHERE tc.m_is_ctc OR tc.m_code = 'CTC-BULK'), 
                0
            )::NUMERIC, 3) as p_total_consumed,
            ROUND((
                COALESCE(SUM(tt.total_rcvd - tt.total_ret), 0) - 
                COALESCE((SELECT SUM(tc.total_cons) FROM tea_consumed tc WHERE tc.m_is_ctc OR tc.m_code = 'CTC-BULK'), 0)
            )::NUMERIC, 3) as p_balance,
            'Various Estates (CTC Bulk Pool)'::TEXT as p_vendor,
            'CTC'::TEXT as p_tea_type
        FROM tea_transfers tt
        WHERE tt.m_is_ctc = TRUE
    ),
    -- Non-CTC Individual Rows
    non_ctc_rows AS (
        SELECT 
            2 as sort_priority,
            tt.m_code as p_code,
            COALESCE(NULLIF(TRIM(m.description), ''), tt.m_desc, tt.m_code) as p_desc,
            COALESCE(NULLIF(TRIM(m.category), ''), tt.m_cat, 'TEA') as p_cat,
            COALESCE(NULLIF(TRIM(m.unit), ''), tt.m_unit, 'kg') as p_unit,
            ROUND((tt.total_rcvd - tt.total_ret)::NUMERIC, 3) as p_net_transferred,
            ROUND(COALESCE(tc.total_cons, 0)::NUMERIC, 3) as p_total_consumed,
            ROUND((tt.total_rcvd - tt.total_ret - COALESCE(tc.total_cons, 0))::NUMERIC, 3) as p_balance,
            public.get_material_vendor(tt.m_code, COALESCE(m.description, tt.m_desc, '')) as p_vendor,
            COALESCE(NULLIF(TRIM(m.tea_type), ''), public.detect_tea_type(tt.m_code, COALESCE(m.description, tt.m_desc, ''))) as p_tea_type
        FROM tea_transfers tt
        LEFT JOIN public.materials m ON TRIM(m.material_code) = tt.m_code
        LEFT JOIN tea_consumed tc ON tc.m_code = tt.m_code
        WHERE tt.m_is_ctc = FALSE
          AND tt.total_rcvd > 0.0001
          AND (tt.total_rcvd - tt.total_ret - COALESCE(tc.total_cons, 0)) > 0.0001
    ),
    all_combined AS (
        SELECT * FROM ctc_pool WHERE p_balance > 0.0001
        UNION ALL
        SELECT * FROM non_ctc_rows
    )
    SELECT 
        ac.p_code as material_code,
        ac.p_desc as description,
        ac.p_cat as category,
        ac.p_unit as unit,
        ac.p_net_transferred as net_transferred,
        ac.p_total_consumed as total_consumed,
        ac.p_balance as current_balance,
        ac.p_vendor as vendor_name,
        ac.p_tea_type as tea_type
    FROM all_combined ac
    ORDER BY ac.sort_priority ASC, ac.p_desc ASC;
END;
$$;

-- 3. Stored Procedure: get_tea_material_received_stock (Consolidates CTC into CTC-BULK)
CREATE OR REPLACE FUNCTION public.get_tea_material_received_stock(
    p_search TEXT DEFAULT NULL,
    p_category TEXT DEFAULT NULL,
    p_only_with_balance BOOLEAN DEFAULT FALSE
)
RETURNS TABLE (
    material_code TEXT,
    description TEXT,
    category TEXT,
    unit TEXT,
    total_received NUMERIC,
    total_consumed NUMERIC,
    total_returned NUMERIC,
    current_balance NUMERIC,
    latest_transaction_at TIMESTAMPTZ,
    stock_status TEXT,
    vendor_name TEXT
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
            public.is_ctc_material(TRIM(t.code), MAX(TRIM(t.description))) as m_is_ctc,
            COALESCE(SUM(t.outward), 0) as total_rcvd,
            COALESCE(SUM(t.return_units), 0) as total_ret,
            MAX(COALESCE(t.created_at, t.date::timestamptz)) as latest_transfer_at
        FROM public.transfers t
        WHERE UPPER(TRIM(COALESCE(t.department, ''))) = 'TEA'
          AND TRIM(COALESCE(t.code, '')) != ''
        GROUP BY TRIM(t.code)
    ),
    tea_consumed AS (
        SELECT 
            TRIM(c.material_code) as m_code,
            public.is_ctc_material(TRIM(c.material_code), MAX(TRIM(c.description))) as m_is_ctc,
            COALESCE(SUM(c.consumed_qty), 0) as total_cons,
            MAX(COALESCE(c.created_at, c.date::timestamptz)) as latest_consume_at
        FROM public.tea_consumption_ledger c
        WHERE TRIM(COALESCE(c.material_code, '')) != ''
        GROUP BY TRIM(c.material_code)
    ),
    -- Consolidated CTC Pool
    ctc_summary AS (
        SELECT 
            1 as sort_priority,
            'CTC-BULK'::TEXT as s_code,
            'CTC TEA (BULK)'::TEXT as s_desc,
            'TEA'::TEXT as s_cat,
            'kg'::TEXT as s_unit,
            ROUND(COALESCE(SUM(tt.total_rcvd), 0)::NUMERIC, 3) as s_rcvd,
            ROUND(COALESCE(
                (SELECT SUM(tc.total_cons) FROM tea_consumed tc WHERE tc.m_is_ctc OR tc.m_code = 'CTC-BULK'), 
                0
            )::NUMERIC, 3) as s_consumed,
            ROUND(COALESCE(SUM(tt.total_ret), 0)::NUMERIC, 3) as s_returned,
            ROUND(GREATEST(0, (
                COALESCE(SUM(tt.total_rcvd - tt.total_ret), 0) - 
                COALESCE((SELECT SUM(tc.total_cons) FROM tea_consumed tc WHERE tc.m_is_ctc OR tc.m_code = 'CTC-BULK'), 0)
            ))::NUMERIC, 3) as s_balance,
            MAX(tt.latest_transfer_at) as s_latest_tx,
            'Various Estates (CTC Bulk Pool)'::TEXT as s_vendor
        FROM tea_transfers tt
        WHERE tt.m_is_ctc = TRUE
    ),
    -- Individual Non-CTC Rows
    non_ctc_summary AS (
        SELECT 
            2 as sort_priority,
            tt.m_code as s_code,
            COALESCE(NULLIF(TRIM(m.description), ''), tt.m_desc, tt.m_code) as s_desc,
            COALESCE(NULLIF(TRIM(m.category), ''), tt.m_cat, 'TEA') as s_cat,
            COALESCE(NULLIF(TRIM(m.unit), ''), tt.m_unit, 'kg') as s_unit,
            ROUND(tt.total_rcvd::NUMERIC, 3) as s_rcvd,
            ROUND(COALESCE(tc.total_cons, 0)::NUMERIC, 3) as s_consumed,
            ROUND(tt.total_ret::NUMERIC, 3) as s_returned,
            ROUND(GREATEST(0, (tt.total_rcvd - tt.total_ret - COALESCE(tc.total_cons, 0)))::NUMERIC, 3) as s_balance,
            GREATEST(tt.latest_transfer_at, tc.latest_consume_at) as s_latest_tx,
            public.get_material_vendor(tt.m_code, COALESCE(m.description, tt.m_desc, '')) as s_vendor
        FROM tea_transfers tt
        LEFT JOIN public.materials m ON TRIM(m.material_code) = tt.m_code
        LEFT JOIN tea_consumed tc ON tc.m_code = tt.m_code
        WHERE tt.m_is_ctc = FALSE
          AND tt.total_rcvd > 0.0001
    ),
    combined_rows AS (
        SELECT * FROM ctc_summary
        UNION ALL
        SELECT * FROM non_ctc_summary
    )
    SELECT 
        cr.s_code as material_code,
        cr.s_desc as description,
        cr.s_cat as category,
        cr.s_unit as unit,
        cr.s_rcvd as total_received,
        cr.s_consumed as total_consumed,
        cr.s_returned as total_returned,
        cr.s_balance as current_balance,
        cr.s_latest_tx as latest_transaction_at,
        CASE 
            WHEN cr.s_balance <= 0.0001 THEN 'ZERO_BALANCE'
            WHEN cr.s_balance <= 5.0 THEN 'LOW_STOCK'
            ELSE 'IN_STOCK'
        END as stock_status,
        cr.s_vendor as vendor_name
    FROM combined_rows cr
    WHERE (
        NOT p_only_with_balance OR cr.s_balance > 0.0001
    )
    AND (
        p_category IS NULL OR TRIM(p_category) = '' OR TRIM(p_category) = 'All' OR
        UPPER(TRIM(cr.s_cat)) = UPPER(TRIM(p_category))
    )
    AND (
        p_search IS NULL OR TRIM(p_search) = '' OR
        cr.s_code ILIKE '%' || TRIM(p_search) || '%' OR
        cr.s_desc ILIKE '%' || TRIM(p_search) || '%' OR
        cr.s_vendor ILIKE '%' || TRIM(p_search) || '%'
    )
    ORDER BY cr.sort_priority ASC, cr.s_desc ASC, cr.s_code ASC;
END;
$$;

-- 4. Stored Procedure: record_tea_consumption (Supports CTC-BULK Consumption)
CREATE OR REPLACE FUNCTION public.record_tea_consumption(p_entry JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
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

        -- Calculate total CTC transferred to Tea
        SELECT 
            COALESCE(SUM(t.outward), 0),
            COALESCE(SUM(t.return_units), 0)
        INTO v_total_rcvd, v_total_ret
        FROM public.transfers t
        WHERE UPPER(TRIM(COALESCE(t.department, ''))) = 'TEA'
          AND public.is_ctc_material(TRIM(t.code), TRIM(COALESCE(t.description, ''))) = TRUE;

        -- Calculate total CTC consumed in Tea
        SELECT COALESCE(SUM(c.consumed_qty), 0)
        INTO v_total_consumed
        FROM public.tea_consumption_ledger c
        WHERE c.material_code = 'CTC-BULK' 
           OR public.is_ctc_material(TRIM(c.material_code), TRIM(COALESCE(c.description, ''))) = TRUE;

        v_available := (v_total_rcvd - v_total_ret - v_total_consumed);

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
        tea_type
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
        CASE WHEN v_is_ctc THEN 'CTC' ELSE NULL END
    )
    RETURNING id INTO v_new_id;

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
$$;

-- 5. Stored Procedure: update_tea_consumption (Supports CTC-BULK)
CREATE OR REPLACE FUNCTION public.update_tea_consumption(
    p_id BIGINT,
    p_entry JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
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
    v_is_ctc BOOLEAN := FALSE;
    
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

    IF v_code = 'CTC-BULK' OR v_code = 'CTC' THEN
        v_is_ctc := TRUE;

        SELECT 
            COALESCE(SUM(t.outward), 0),
            COALESCE(SUM(t.return_units), 0)
        INTO v_total_rcvd, v_total_ret
        FROM public.transfers t
        WHERE UPPER(TRIM(COALESCE(t.department, ''))) = 'TEA'
          AND public.is_ctc_material(TRIM(t.code), TRIM(COALESCE(t.description, ''))) = TRUE;

        SELECT COALESCE(SUM(c.consumed_qty), 0)
        INTO v_other_consumed
        FROM public.tea_consumption_ledger c
        WHERE (c.material_code = 'CTC-BULK' OR public.is_ctc_material(TRIM(c.material_code), TRIM(COALESCE(c.description, ''))) = TRUE)
          AND c.id != p_id;

        v_available := (v_total_rcvd - v_total_ret - v_other_consumed);

        IF v_new_consumed > (v_available + 0.0001) THEN
            RAISE EXCEPTION 'Updated consumption (%) exceeds available CTC Bulk balance (%).',
                v_new_consumed, v_available;
        END IF;
    ELSE
        SELECT 
            COALESCE(SUM(outward), 0),
            COALESCE(SUM(return_units), 0)
        INTO v_total_rcvd, v_total_ret
        FROM public.transfers
        WHERE TRIM(code) = v_code 
          AND UPPER(TRIM(COALESCE(department, ''))) = 'TEA';

        SELECT COALESCE(SUM(consumed_qty), 0)
        INTO v_other_consumed
        FROM public.tea_consumption_ledger
        WHERE TRIM(material_code) = v_code AND id != p_id;

        v_available := (v_total_rcvd - v_total_ret - v_other_consumed);

        IF v_new_consumed > (v_available + 0.0001) THEN
            RAISE EXCEPTION 'Updated consumption (%) exceeds available Tea balance (%).',
                v_new_consumed, v_available;
        END IF;
    END IF;

    v_new_taken := COALESCE((p_entry->>'taken_qty')::NUMERIC, v_available);
    v_new_balance := (v_available - v_new_consumed);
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
$$;

-- 6. Stored Procedure: get_tea_material_fifo_lots (Supports CTC-BULK FIFO Lots)
CREATE OR REPLACE FUNCTION public.get_tea_material_fifo_lots(p_material_code TEXT)
RETURNS TABLE (
    transfer_id BIGINT,
    lot_no TEXT,
    received_date DATE,
    received_at TIMESTAMPTZ,
    transferred_qty NUMERIC,
    consumed_qty NUMERIC,
    available_qty NUMERIC,
    uom TEXT,
    vendor_name TEXT,
    is_oldest_fifo BOOLEAN
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
    IF TRIM(p_material_code) = 'CTC-BULK' OR TRIM(p_material_code) = 'CTC' THEN
        RETURN QUERY
        WITH rcvd AS (
            SELECT 
                t.id,
                COALESCE(NULLIF(TRIM(t.lot_no), ''), 'LOT-' || TO_CHAR(t.date, 'DDD')) as lot,
                t.date as r_date,
                t.created_at as r_created_at,
                (t.outward - t.return_units) as net_in,
                COALESCE(t.units, 'kg') as unit_val,
                public.get_material_vendor(t.code, COALESCE(t.description, '')) as v_name,
                ROW_NUMBER() OVER (ORDER BY t.date ASC, t.created_at ASC, t.id ASC) as fifo_rank
            FROM public.transfers t
            WHERE UPPER(TRIM(COALESCE(t.department, ''))) = 'TEA'
              AND public.is_ctc_material(TRIM(t.code), TRIM(COALESCE(t.description, ''))) = TRUE
              AND (t.outward - t.return_units) > 0.0001
        ),
        consumed_by_lot AS (
            SELECT 
                COALESCE(NULLIF(TRIM(c.lot_no), ''), 'LOT-' || TO_CHAR(c.date, 'DDD')) as lot,
                COALESCE(SUM(c.consumed_qty), 0) as tot_cons
            FROM public.tea_consumption_ledger c
            WHERE c.material_code = 'CTC-BULK' 
               OR public.is_ctc_material(TRIM(c.material_code), TRIM(COALESCE(c.description, ''))) = TRUE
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
            r.v_name as vendor_name,
            (r.fifo_rank = 1) as is_oldest_fifo
        FROM rcvd r
        LEFT JOIN consumed_by_lot cl ON cl.lot = r.lot
        ORDER BY r.r_date ASC, r.r_created_at ASC, r.id ASC;
    ELSE
        -- Individual material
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
$$;
