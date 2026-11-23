-- ============================================================================
-- BENCHMARK MMS — ASSAM TEA STORE HOUSE LEDGER & INTEGRATION MIGRATION
-- ============================================================================

-- 1. Helper function: Identify whether a material code is Assam Tea
CREATE OR REPLACE FUNCTION public.is_assam_tea(p_code TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_desc TEXT;
BEGIN
    IF p_code IS NULL OR TRIM(p_code) = '' THEN
        RETURN FALSE;
    END IF;

    -- Authoritative material codes for Assam Tea in Material Master
    IF TRIM(p_code) IN ('2006', '2007', '2008', '2009', '2010', '2011', '2012') THEN
        RETURN TRUE;
    END IF;

    IF UPPER(TRIM(p_code)) IN ('ASSAM', 'ASSAM_TEA', 'ASSAM-TEA') THEN
        RETURN TRUE;
    END IF;

    -- Lookup description from materials table
    SELECT description INTO v_desc
    FROM public.materials
    WHERE material_code = TRIM(p_code);

    IF v_desc IS NOT NULL THEN
        IF UPPER(v_desc) LIKE '%ASSAM%TEA%' 
           OR UPPER(v_desc) LIKE '%-ASSAM TEA'
           OR UPPER(v_desc) LIKE '%- ASSAM TEA'
           OR UPPER(v_desc) = 'ASSAM TEA' THEN
            RETURN TRUE;
        END IF;
    END IF;

    RETURN FALSE;
END;
$$;

-- 2. Create the Assam Tea Store House Ledger Table
CREATE TABLE IF NOT EXISTS public.tea_store_house_ledger (
    id BIGSERIAL PRIMARY KEY,
    transaction_type TEXT NOT NULL CHECK (transaction_type IN ('RECEIVED', 'TAKEN')),
    material_code TEXT NOT NULL,
    material_name TEXT NOT NULL,
    quantity NUMERIC(15, 3) NOT NULL CHECK (quantity > 0),
    uom TEXT NOT NULL DEFAULT 'KG',
    balance_after NUMERIC(15, 3) NOT NULL CHECK (balance_after >= 0),
    transfer_id BIGINT REFERENCES public.transfers(id) ON DELETE SET NULL,
    transfer_ref TEXT,
    performed_by TEXT NOT NULL,
    notes TEXT,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),
    date DATE NOT NULL DEFAULT CURRENT_DATE,
    idempotency_key TEXT UNIQUE
);

CREATE INDEX IF NOT EXISTS idx_tea_store_house_ledger_mat ON public.tea_store_house_ledger(material_code);
CREATE INDEX IF NOT EXISTS idx_tea_store_house_ledger_created ON public.tea_store_house_ledger(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_tea_store_house_ledger_type ON public.tea_store_house_ledger(transaction_type);
CREATE INDEX IF NOT EXISTS idx_tea_store_house_ledger_trf ON public.tea_store_house_ledger(transfer_id);

-- Enable RLS
ALTER TABLE public.tea_store_house_ledger ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Allow read tea_store_house_ledger" ON public.tea_store_house_ledger;
CREATE POLICY "Allow read tea_store_house_ledger" ON public.tea_store_house_ledger
FOR SELECT TO authenticated, anon USING (true);

DROP POLICY IF EXISTS "Allow insert tea_store_house_ledger" ON public.tea_store_house_ledger;
CREATE POLICY "Allow insert tea_store_house_ledger" ON public.tea_store_house_ledger
FOR INSERT TO authenticated WITH CHECK (true);

DROP POLICY IF EXISTS "Allow update tea_store_house_ledger" ON public.tea_store_house_ledger;
CREATE POLICY "Allow update tea_store_house_ledger" ON public.tea_store_house_ledger
FOR UPDATE TO authenticated USING (true);

DROP POLICY IF EXISTS "Allow delete tea_store_house_ledger" ON public.tea_store_house_ledger;
CREATE POLICY "Allow delete tea_store_house_ledger" ON public.tea_store_house_ledger
FOR DELETE TO authenticated USING (true);

-- 3. Dedicated function & trigger on public.transfers
-- When Admin transfers Assam Tea to Tea department, automatically record receipt in Store House
CREATE OR REPLACE FUNCTION public.sync_transfer_to_tea_store_house()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_current_bal NUMERIC(15, 3) := 0;
    v_new_bal NUMERIC(15, 3) := 0;
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.department IS NOT NULL 
           AND UPPER(TRIM(NEW.department)) = 'TEA' 
           AND NEW.outward > 0 
           AND public.is_assam_tea(NEW.code) THEN

            -- Calculate current balance for this material code
            SELECT COALESCE(SUM(CASE WHEN transaction_type = 'RECEIVED' THEN quantity ELSE -quantity END), 0)
            INTO v_current_bal
            FROM public.tea_store_house_ledger
            WHERE material_code = NEW.code;

            v_new_bal := v_current_bal + NEW.outward;

            INSERT INTO public.tea_store_house_ledger (
                transaction_type,
                material_code,
                material_name,
                quantity,
                uom,
                balance_after,
                transfer_id,
                transfer_ref,
                performed_by,
                notes,
                created_at,
                date,
                idempotency_key
            ) VALUES (
                'RECEIVED',
                NEW.code,
                COALESCE(NULLIF(TRIM(NEW.description), ''), 'Assam Tea'),
                NEW.outward,
                COALESCE(NULLIF(TRIM(NEW.units), ''), 'KG'),
                v_new_bal,
                NEW.id,
                'TRF-' || NEW.id,
                COALESCE(NULLIF(TRIM(NEW.person), ''), 'Admin'),
                'Transferred from Admin Store to Tea Store House',
                COALESCE(NEW.created_at, NOW()),
                COALESCE(NEW.date, CURRENT_DATE),
                'trf_sh_' || NEW.id
            )
            ON CONFLICT (idempotency_key) DO NOTHING;
        END IF;

    ELSIF TG_OP = 'DELETE' THEN
        -- If transfer is deleted, remove corresponding receipt and recompute balances
        IF OLD.id IS NOT NULL THEN
            DELETE FROM public.tea_store_house_ledger WHERE transfer_id = OLD.id;
        END IF;

    ELSIF TG_OP = 'UPDATE' THEN
        -- If transfer outward quantity or material changed
        IF OLD.id IS NOT NULL AND (OLD.outward != NEW.outward OR OLD.code != NEW.code) THEN
            DELETE FROM public.tea_store_house_ledger WHERE transfer_id = OLD.id;
            
            IF NEW.department IS NOT NULL 
               AND UPPER(TRIM(NEW.department)) = 'TEA' 
               AND NEW.outward > 0 
               AND public.is_assam_tea(NEW.code) THEN

                SELECT COALESCE(SUM(CASE WHEN transaction_type = 'RECEIVED' THEN quantity ELSE -quantity END), 0)
                INTO v_current_bal
                FROM public.tea_store_house_ledger
                WHERE material_code = NEW.code;

                v_new_bal := v_current_bal + NEW.outward;

                INSERT INTO public.tea_store_house_ledger (
                    transaction_type,
                    material_code,
                    material_name,
                    quantity,
                    uom,
                    balance_after,
                    transfer_id,
                    transfer_ref,
                    performed_by,
                    notes,
                    created_at,
                    date,
                    idempotency_key
                ) VALUES (
                    'RECEIVED',
                    NEW.code,
                    COALESCE(NULLIF(TRIM(NEW.description), ''), 'Assam Tea'),
                    NEW.outward,
                    COALESCE(NULLIF(TRIM(NEW.units), ''), 'KG'),
                    v_new_bal,
                    NEW.id,
                    'TRF-' || NEW.id,
                    COALESCE(NULLIF(TRIM(NEW.person), ''), 'Admin'),
                    'Transferred from Admin Store to Tea Store House',
                    COALESCE(NEW.created_at, NOW()),
                    COALESCE(NEW.date, CURRENT_DATE),
                    'trf_sh_' || NEW.id
                )
                ON CONFLICT (idempotency_key) DO UPDATE
                SET quantity = EXCLUDED.quantity,
                    balance_after = EXCLUDED.balance_after;
            END IF;
        END IF;
    END IF;

    RETURN COALESCE(NEW, OLD);
END;
$$;

DROP TRIGGER IF EXISTS trg_transfers_tea_store_house ON public.transfers;
CREATE TRIGGER trg_transfers_tea_store_house
AFTER INSERT OR UPDATE OR DELETE ON public.transfers
FOR EACH ROW
EXECUTE FUNCTION public.sync_transfer_to_tea_store_house();

-- 4. RPC: Take Stock from Assam Tea Store House
CREATE OR REPLACE FUNCTION public.take_tea_store_house_stock(
    p_material_code TEXT,
    p_quantity NUMERIC,
    p_person TEXT,
    p_notes TEXT DEFAULT NULL,
    p_idempotency_key TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_code TEXT;
    v_person TEXT;
    v_notes TEXT;
    v_qty NUMERIC(15, 3);
    v_total_rcvd NUMERIC(15, 3) := 0;
    v_total_taken NUMERIC(15, 3) := 0;
    v_current_bal NUMERIC(15, 3) := 0;
    v_new_bal NUMERIC(15, 3) := 0;
    v_mat_name TEXT;
    v_mat_unit TEXT;
    v_new_id BIGINT;
    v_ref TEXT;
    v_result JSONB;
    v_cached JSONB;
BEGIN
    -- Idempotency check
    IF p_idempotency_key IS NOT NULL AND TRIM(p_idempotency_key) != '' THEN
        SELECT to_jsonb(r) INTO v_cached
        FROM public.tea_store_house_ledger r
        WHERE idempotency_key = TRIM(p_idempotency_key);

        IF v_cached IS NOT NULL THEN
            RETURN v_cached;
        END IF;
    END IF;

    v_code := TRIM(COALESCE(p_material_code, ''));
    IF v_code = '' THEN
        RAISE EXCEPTION 'Material code is required.';
    END IF;

    IF NOT public.is_assam_tea(v_code) THEN
        RAISE EXCEPTION 'Material "%" is not a registered Assam Tea material.', v_code;
    END IF;

    v_qty := ROUND(COALESCE(p_quantity, 0)::NUMERIC, 3);
    IF v_qty <= 0 THEN
        RAISE EXCEPTION 'Quantity taken must be greater than zero.';
    END IF;

    v_person := TRIM(COALESCE(p_person, ''));
    IF v_person = '' THEN
        RAISE EXCEPTION 'Person taking the material is required.';
    END IF;

    v_notes := TRIM(COALESCE(p_notes, ''));

    -- Lookup material in materials table
    SELECT description, unit INTO v_mat_name, v_mat_unit
    FROM public.materials
    WHERE material_code = v_code;

    IF v_mat_name IS NULL THEN
        v_mat_name := 'Assam Tea (' || v_code || ')';
    END IF;
    IF v_mat_unit IS NULL OR TRIM(v_mat_unit) = '' THEN
        v_mat_unit := 'KG';
    END IF;

    -- Concurrency Protection: Lock rows for this material in tea_store_house_ledger
    PERFORM id FROM public.tea_store_house_ledger
    WHERE material_code = v_code
    FOR UPDATE;

    -- Compute current balance: Total Receipts - Total Confirmed Takes
    SELECT 
        COALESCE(SUM(CASE WHEN transaction_type = 'RECEIVED' THEN quantity ELSE 0 END), 0),
        COALESCE(SUM(CASE WHEN transaction_type = 'TAKEN' THEN quantity ELSE 0 END), 0)
    INTO v_total_rcvd, v_total_taken
    FROM public.tea_store_house_ledger
    WHERE material_code = v_code;

    v_current_bal := v_total_rcvd - v_total_taken;

    IF v_current_bal <= 0.0001 THEN
        RAISE EXCEPTION 'Cannot take stock: Store House balance for % is 0.000 %.', v_mat_name, v_mat_unit;
    END IF;

    IF v_qty > (v_current_bal + 0.0001) THEN
        RAISE EXCEPTION 'Insufficient Store House stock for %. Requested: % %, Available: % %.',
            v_mat_name, v_qty, v_mat_unit, v_current_bal, v_mat_unit;
    END IF;

    v_new_bal := v_current_bal - v_qty;

    INSERT INTO public.tea_store_house_ledger (
        transaction_type,
        material_code,
        material_name,
        quantity,
        uom,
        balance_after,
        transfer_id,
        transfer_ref,
        performed_by,
        notes,
        created_at,
        date,
        idempotency_key
    ) VALUES (
        'TAKEN',
        v_code,
        v_mat_name,
        v_qty,
        v_mat_unit,
        v_new_bal,
        NULL,
        NULL,
        v_person,
        v_notes,
        NOW(),
        CURRENT_DATE,
        NULLIF(TRIM(p_idempotency_key), '')
    )
    RETURNING id INTO v_new_id;

    -- Generate reference number: SH-TK-<id>
    v_ref := 'SH-TK-' || v_new_id;
    UPDATE public.tea_store_house_ledger
    SET transfer_ref = v_ref
    WHERE id = v_new_id;

    SELECT to_jsonb(r) INTO v_result
    FROM public.tea_store_house_ledger r
    WHERE id = v_new_id;

    RETURN v_result;
END;
$$;

-- 5. RPC: Get Assam Tea Store House Summary
CREATE OR REPLACE FUNCTION public.get_tea_store_house_summary(p_material_code TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_code TEXT := TRIM(COALESCE(p_material_code, ''));
    v_total_rcvd NUMERIC(15, 3) := 0;
    v_total_taken NUMERIC(15, 3) := 0;
    v_available NUMERIC(15, 3) := 0;
    v_latest_tx TIMESTAMP WITH TIME ZONE;
    v_mat_name TEXT := 'Assam Tea';
    v_mat_code TEXT := v_code;
    v_uom TEXT := 'KG';
    v_tx_count INT := 0;
    v_materials_list JSONB;
BEGIN
    -- If no specific code passed, or if 'ALL', find if there is an active material or aggregate
    IF v_code = '' OR v_code = 'ALL' THEN
        -- Get the most recent Assam Tea material with activity
        SELECT material_code, material_name, uom
        INTO v_mat_code, v_mat_name, v_uom
        FROM public.tea_store_house_ledger
        ORDER BY created_at DESC
        LIMIT 1;

        IF v_mat_code IS NULL THEN
            -- Fallback to first Assam Tea material from master
            SELECT material_code, description, unit
            INTO v_mat_code, v_mat_name, v_uom
            FROM public.materials
            WHERE public.is_assam_tea(material_code)
            ORDER BY material_code ASC
            LIMIT 1;
        END IF;

        IF v_mat_code IS NULL THEN
            v_mat_code := 'ASSAM-TEA';
            v_mat_name := 'Assam Tea';
            v_uom := 'KG';
        END IF;
    ELSE
        SELECT description, unit INTO v_mat_name, v_uom
        FROM public.materials
        WHERE material_code = v_code;

        IF v_mat_name IS NULL THEN
            SELECT material_name, uom INTO v_mat_name, v_uom
            FROM public.tea_store_house_ledger
            WHERE material_code = v_code
            LIMIT 1;
        END IF;

        IF v_mat_name IS NULL THEN
            v_mat_name := 'Assam Tea';
        END IF;
    END IF;

    -- Calculate balances for the active/selected material
    SELECT 
        COALESCE(SUM(CASE WHEN transaction_type = 'RECEIVED' THEN quantity ELSE 0 END), 0),
        COALESCE(SUM(CASE WHEN transaction_type = 'TAKEN' THEN quantity ELSE 0 END), 0),
        MAX(created_at),
        COUNT(*)
    INTO v_total_rcvd, v_total_taken, v_latest_tx, v_tx_count
    FROM public.tea_store_house_ledger
    WHERE (v_code = '' OR v_code = 'ALL' OR material_code = v_code);

    v_available := GREATEST(0, v_total_rcvd - v_total_taken);

    -- Build list of all available Assam Tea materials in master for dropdown/switching
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'code', m.material_code,
        'name', m.description,
        'unit', COALESCE(m.unit, 'KG')
    ) ORDER BY m.material_code), '[]'::jsonb)
    INTO v_materials_list
    FROM public.materials m
    WHERE public.is_assam_tea(m.material_code);

    RETURN jsonb_build_object(
        'material_code', v_mat_code,
        'material_name', v_mat_name,
        'uom', COALESCE(v_uom, 'KG'),
        'available_stock', v_available,
        'total_received', v_total_rcvd,
        'total_taken', v_total_taken,
        'latest_transaction_at', v_latest_tx,
        'transaction_count', v_tx_count,
        'materials_list', v_materials_list
    );
END;
$$;

-- 6. RPC: Get Assam Tea Store House Transactions History
CREATE OR REPLACE FUNCTION public.get_tea_store_house_transactions(
    p_material_code TEXT DEFAULT NULL,
    p_search TEXT DEFAULT NULL,
    p_type TEXT DEFAULT NULL,
    p_from_date DATE DEFAULT NULL,
    p_to_date DATE DEFAULT NULL,
    p_limit INT DEFAULT 100,
    p_offset INT DEFAULT 0
)
RETURNS TABLE(
    id BIGINT,
    transaction_type TEXT,
    material_code TEXT,
    material_name TEXT,
    quantity NUMERIC,
    uom TEXT,
    balance_after NUMERIC,
    transfer_id BIGINT,
    transfer_ref TEXT,
    performed_by TEXT,
    notes TEXT,
    created_at TIMESTAMP WITH TIME ZONE,
    date DATE
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
    RETURN QUERY
    SELECT 
        l.id,
        l.transaction_type,
        l.material_code,
        l.material_name,
        l.quantity,
        l.uom,
        l.balance_after,
        l.transfer_id,
        l.transfer_ref,
        l.performed_by,
        l.notes,
        l.created_at,
        l.date
    FROM public.tea_store_house_ledger l
    WHERE (
        p_material_code IS NULL OR TRIM(p_material_code) = '' OR TRIM(p_material_code) = 'ALL' OR
        l.material_code = TRIM(p_material_code)
    )
    AND (
        p_type IS NULL OR TRIM(p_type) = '' OR TRIM(p_type) = 'ALL' OR
        l.transaction_type = UPPER(TRIM(p_type))
    )
    AND (p_from_date IS NULL OR l.date >= p_from_date)
    AND (p_to_date IS NULL OR l.date <= p_to_date)
    AND (
        p_search IS NULL OR TRIM(p_search) = '' OR
        l.transfer_ref ILIKE '%' || TRIM(p_search) || '%' OR
        l.performed_by ILIKE '%' || TRIM(p_search) || '%' OR
        l.material_name ILIKE '%' || TRIM(p_search) || '%' OR
        l.material_code ILIKE '%' || TRIM(p_search) || '%' OR
        l.notes ILIKE '%' || TRIM(p_search) || '%'
    )
    ORDER BY l.created_at DESC, l.id DESC
    LIMIT COALESCE(p_limit, 100)
    OFFSET COALESCE(p_offset, 0);
END;
$$;

-- 7. Update get_owner_admin_live_stock to include store_house_stock
DROP FUNCTION IF EXISTS public.get_owner_admin_live_stock(text);

CREATE OR REPLACE FUNCTION public.get_owner_admin_live_stock(p_search text DEFAULT NULL::text)
 RETURNS TABLE(
    material_code text,
    description text,
    category text,
    unit text,
    admin_stock numeric,
    tea_stock numeric,
    chocolate_stock numeric,
    other_stock numeric,
    store_house_stock numeric,
    total_transferred numeric,
    total_system_stock numeric,
    last_transaction_at timestamp with time zone
 )
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
    BEGIN
        RETURN QUERY
        WITH trf_summary AS (
            SELECT 
                t.code,
                COALESCE(SUM(CASE WHEN UPPER(TRIM(COALESCE(t.department, ''))) = 'TEA' THEN (t.outward - t.return_units) ELSE 0 END), 0)::NUMERIC as tea_trf,
                COALESCE(SUM(CASE WHEN UPPER(TRIM(COALESCE(t.department, ''))) = 'CHOCOLATE' THEN (t.outward - t.return_units) ELSE 0 END), 0)::NUMERIC as choc_trf,
                COALESCE(SUM(CASE WHEN UPPER(TRIM(COALESCE(t.department, ''))) NOT IN ('TEA', 'CHOCOLATE') THEN (t.outward - t.return_units) ELSE 0 END), 0)::NUMERIC as other_trf,
                COALESCE(SUM(t.outward - t.return_units), 0)::NUMERIC as tot_trf,
                MAX(COALESCE(t.created_at, t.date::timestamp with time zone)) as max_trf_at
            FROM public.transfers t
            GROUP BY t.code
        ),
        tea_consumed_summary AS (
            SELECT 
                c.material_code as code,
                COALESCE(SUM(c.consumed_qty), 0)::NUMERIC as tea_consumed,
                MAX(COALESCE(c.created_at, c.date::timestamp with time zone)) as max_consumption_at
            FROM public.tea_consumption_ledger c
            GROUP BY c.material_code
        ),
        store_house_summary AS (
            SELECT
                l.material_code as code,
                COALESCE(SUM(CASE WHEN l.transaction_type = 'RECEIVED' THEN l.quantity ELSE -l.quantity END), 0)::NUMERIC as sh_balance,
                MAX(l.created_at) as max_sh_at
            FROM public.tea_store_house_ledger l
            GROUP BY l.material_code
        ),
        choc_consumed_summary AS (
            SELECT 
                c.material_code as code,
                COALESCE(SUM(c.consumed_qty), 0)::NUMERIC as choc_consumed,
                MAX(COALESCE(c.created_at, c.date::timestamp with time zone)) as max_choc_consumption_at
            FROM public.chocolate_consumption_ledger c
            GROUP BY c.material_code
        ),
        inv_summary AS (
            SELECT 
                ii.material as code,
                MAX(COALESCE(i.created_at, i.date::timestamp with time zone)) as max_inv_at
            FROM public.invoice_items ii
            JOIN public.invoices i ON i.id = ii.invoice_id
            GROUP BY ii.material
        )
        SELECT 
            m.material_code,
            m.description,
            COALESCE(m.category, 'General') as category,
            COALESCE(m.unit, 'kg') as unit,
            ROUND(COALESCE(m.quantity, 0)::NUMERIC, 3) as admin_stock,
            ROUND(GREATEST(0, COALESCE(ts.tea_trf, 0) - COALESCE(tc.tea_consumed, 0))::NUMERIC, 3) as tea_stock,
            ROUND(GREATEST(0, COALESCE(ts.choc_trf, 0) - COALESCE(cc.choc_consumed, 0))::NUMERIC, 3) as chocolate_stock,
            ROUND(COALESCE(ts.other_trf, 0)::NUMERIC, 3) as other_stock,
            ROUND(GREATEST(0, COALESCE(sh.sh_balance, 0))::NUMERIC, 3) as store_house_stock,
            ROUND((GREATEST(0, COALESCE(ts.tea_trf, 0) - COALESCE(tc.tea_consumed, 0)) + GREATEST(0, COALESCE(ts.choc_trf, 0) - COALESCE(cc.choc_consumed, 0)) + COALESCE(ts.other_trf, 0))::NUMERIC, 3) as total_transferred,
            ROUND((COALESCE(m.quantity, 0) + GREATEST(0, COALESCE(ts.tea_trf, 0) - COALESCE(tc.tea_consumed, 0)) + GREATEST(0, COALESCE(ts.choc_trf, 0) - COALESCE(cc.choc_consumed, 0)) + COALESCE(ts.other_trf, 0))::NUMERIC, 3) as total_system_stock,
            GREATEST(m.last_updated, ts.max_trf_at, tc.max_consumption_at, cc.max_choc_consumption_at, invs.max_inv_at, sh.max_sh_at) as last_transaction_at
        FROM public.materials m
        LEFT JOIN trf_summary ts ON ts.code = m.material_code
        LEFT JOIN tea_consumed_summary tc ON tc.code = m.material_code
        LEFT JOIN store_house_summary sh ON sh.code = m.material_code
        LEFT JOIN choc_consumed_summary cc ON cc.code = m.material_code
        LEFT JOIN inv_summary invs ON invs.code = m.material_code
        WHERE (
            p_search IS NULL OR TRIM(p_search) = '' OR
            m.material_code ILIKE '%' || TRIM(p_search) || '%' OR
            m.description ILIKE '%' || TRIM(p_search) || '%' OR
            m.category ILIKE '%' || TRIM(p_search) || '%'
        )
        ORDER BY 
            (COALESCE(m.quantity, 0) + GREATEST(0, COALESCE(ts.tea_trf, 0) - COALESCE(tc.tea_consumed, 0)) + GREATEST(0, COALESCE(ts.choc_trf, 0) - COALESCE(cc.choc_consumed, 0)) + COALESCE(ts.other_trf, 0)) DESC,
            m.material_code ASC;
    END;
$function$;

-- 8. Permissions & Grants
GRANT ALL ON public.tea_store_house_ledger TO postgres, authenticated, service_role;
GRANT SELECT ON public.tea_store_house_ledger TO anon;
GRANT USAGE, SELECT ON SEQUENCE public.tea_store_house_ledger_id_seq TO postgres, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_assam_tea(text) TO authenticated, anon, service_role;
GRANT EXECUTE ON FUNCTION public.take_tea_store_house_stock(text, numeric, text, text, text) TO authenticated, anon, service_role;
GRANT EXECUTE ON FUNCTION public.get_tea_store_house_summary(text) TO authenticated, anon, service_role;
GRANT EXECUTE ON FUNCTION public.get_tea_store_house_transactions(text, text, text, date, date, int, int) TO authenticated, anon, service_role;
GRANT EXECUTE ON FUNCTION public.get_owner_admin_live_stock(text) TO authenticated, anon, service_role;

