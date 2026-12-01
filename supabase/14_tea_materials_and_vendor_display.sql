-- Migration 14: Tea Consume Materials Restriction and Vendor Name Display
-- Authoritative Tea Eligible Materials RPC, Vendor Lookup Helper, and Tea Material Received RPC

-- 1. Helper function to retrieve the associated vendor for any material code
CREATE OR REPLACE FUNCTION public.get_material_vendor(p_code text, p_desc text DEFAULT '')
RETURNS text
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_vendor text;
BEGIN
    IF p_code IS NULL OR TRIM(p_code) = '' THEN
        RETURN 'N/A';
    END IF;

    -- 1. Check latest invoice vendor via material_lots -> invoices
    SELECT TRIM(inv.vendor) INTO v_vendor
    FROM public.material_lots ml
    JOIN public.invoices inv ON inv.id = ml.invoice_id
    WHERE ml.material_code = TRIM(p_code)
      AND inv.vendor IS NOT NULL 
      AND TRIM(inv.vendor) != ''
    ORDER BY ml.id DESC
    LIMIT 1;

    IF v_vendor IS NOT NULL AND v_vendor != '' THEN
        RETURN v_vendor;
    END IF;

    -- 2. Check latest invoice vendor via invoice_items -> invoices
    SELECT TRIM(inv2.vendor) INTO v_vendor
    FROM public.invoice_items ii
    JOIN public.invoices inv2 ON inv2.id = ii.invoice_id
    WHERE (ii.material = TRIM(p_code) OR (p_desc IS NOT NULL AND p_desc != '' AND ii.material = TRIM(p_desc)))
      AND inv2.vendor IS NOT NULL 
      AND TRIM(inv2.vendor) != ''
    ORDER BY ii.id DESC
    LIMIT 1;

    IF v_vendor IS NOT NULL AND v_vendor != '' THEN
        RETURN v_vendor;
    END IF;

    -- 3. Check vendors master table by material substring match
    SELECT TRIM(name) INTO v_vendor
    FROM public.vendors
    WHERE material ILIKE '%' || TRIM(p_code) || '%'
       OR (p_desc IS NOT NULL AND p_desc != '' AND material ILIKE '%' || TRIM(p_desc) || '%')
    ORDER BY id DESC
    LIMIT 1;

    IF v_vendor IS NOT NULL AND v_vendor != '' THEN
        RETURN v_vendor;
    END IF;

    RETURN 'N/A';
END;
$$;

-- 2. Authoritative RPC: Get Materials strictly eligible for Tea Consumption
-- Only materials transferred from Admin to Tea with a positive available Tea balance
CREATE OR REPLACE FUNCTION public.get_tea_eligible_materials()
RETURNS TABLE (
    material_code TEXT,
    description TEXT,
    category TEXT,
    unit TEXT,
    net_transferred NUMERIC(15, 3),
    total_consumed NUMERIC(15, 3),
    current_balance NUMERIC(15, 3),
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
        public.get_material_vendor(tt.m_code, COALESCE(m.description, tt.m_desc, '')) as vendor_name
    FROM tea_transfers tt
    LEFT JOIN public.materials m ON TRIM(m.material_code) = tt.m_code
    LEFT JOIN tea_consumed tc ON tc.m_code = tt.m_code
    WHERE tt.total_rcvd > 0.0001
      AND (tt.total_rcvd - tt.total_ret - COALESCE(tc.total_cons, 0)) > 0.0001
    ORDER BY description ASC, material_code ASC;
END;
$$;

-- 3. Authoritative RPC: Tea Material Received Live Stock (All Materials in Tea) with Vendor
CREATE OR REPLACE FUNCTION public.get_tea_material_received_stock(
    p_search TEXT DEFAULT NULL,
    p_category TEXT DEFAULT NULL,
    p_only_with_balance BOOLEAN DEFAULT false
)
RETURNS TABLE (
    material_code TEXT,
    description TEXT,
    category TEXT,
    unit TEXT,
    total_received NUMERIC(15, 3),
    total_consumed NUMERIC(15, 3),
    total_returned NUMERIC(15, 3),
    current_balance NUMERIC(15, 3),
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
            COALESCE(SUM(c.consumed_qty), 0) as total_cons,
            MAX(COALESCE(c.created_at, c.date::timestamptz)) as latest_consume_at
        FROM public.tea_consumption_ledger c
        WHERE TRIM(COALESCE(c.material_code, '')) != ''
        GROUP BY TRIM(c.material_code)
    ),
    calculated AS (
        SELECT 
            tt.m_code as c_code,
            COALESCE(NULLIF(TRIM(m.description), ''), tt.m_desc, tt.m_code) as c_desc,
            COALESCE(NULLIF(TRIM(m.category), ''), tt.m_cat, 'TEA') as c_cat,
            COALESCE(NULLIF(TRIM(m.unit), ''), tt.m_unit, 'kg') as c_unit,
            ROUND(tt.total_rcvd::NUMERIC, 3) as c_rcvd,
            ROUND(COALESCE(tc.total_cons, 0)::NUMERIC, 3) as c_consumed,
            ROUND(tt.total_ret::NUMERIC, 3) as c_returned,
            ROUND(GREATEST(0, (tt.total_rcvd - tt.total_ret - COALESCE(tc.total_cons, 0)))::NUMERIC, 3) as c_balance,
            GREATEST(tt.latest_transfer_at, tc.latest_consume_at) as c_latest_tx,
            public.get_material_vendor(tt.m_code, COALESCE(m.description, tt.m_desc, '')) as c_vendor
        FROM tea_transfers tt
        LEFT JOIN public.materials m ON TRIM(m.material_code) = tt.m_code
        LEFT JOIN tea_consumed tc ON tc.m_code = tt.m_code
        WHERE tt.total_rcvd > 0.0001
    )
    SELECT 
        c_code as material_code,
        c_desc as description,
        c_cat as category,
        c_unit as unit,
        c_rcvd as total_received,
        c_consumed as total_consumed,
        c_returned as total_returned,
        c_balance as current_balance,
        c_latest_tx as latest_transaction_at,
        CASE 
            WHEN c_balance <= 0.0001 THEN 'ZERO_BALANCE'
            WHEN c_balance <= 5.0 THEN 'LOW_STOCK'
            ELSE 'IN_STOCK'
        END as stock_status,
        c_vendor as vendor_name
    FROM calculated
    WHERE (
        NOT p_only_with_balance OR c_balance > 0.0001
    )
    AND (
        p_category IS NULL OR TRIM(p_category) = '' OR TRIM(p_category) = 'All' OR
        UPPER(TRIM(c_cat)) = UPPER(TRIM(p_category))
    )
    AND (
        p_search IS NULL OR TRIM(p_search) = '' OR
        c_code ILIKE '%' || TRIM(p_search) || '%' OR
        c_desc ILIKE '%' || TRIM(p_search) || '%' OR
        c_vendor ILIKE '%' || TRIM(p_search) || '%'
    )
    ORDER BY c_desc ASC, c_code ASC;
END;
$$;

-- 4. Update get_live_materials_summary to include vendor_name as well
DROP FUNCTION IF EXISTS public.get_live_materials_summary(text, text, text, text, date, date, integer, integer, integer);

CREATE OR REPLACE FUNCTION public.get_live_materials_summary(
    p_search text DEFAULT NULL::text, 
    p_category text DEFAULT NULL::text, 
    p_grade text DEFAULT NULL::text, 
    p_status text DEFAULT 'all'::text, 
    p_from_date date DEFAULT NULL::date, 
    p_to_date date DEFAULT NULL::date, 
    p_limit integer DEFAULT 1000, 
    p_offset integer DEFAULT 0, 
    p_expiry_days integer DEFAULT NULL::integer
)
RETURNS TABLE(
    id bigint, 
    material_code text, 
    description text, 
    category text, 
    grade text, 
    opening_stock numeric, 
    purchased numeric, 
    transfer_out numeric, 
    return_in numeric, 
    closing_stock numeric, 
    shelves_bin text, 
    reorder_level numeric, 
    unit text, 
    lot_count integer, 
    earliest_expiry date,
    vendor_name text
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $function$
    DECLARE
        v_alert_days INT := 30;
        v_val JSONB;
        v_start_date DATE;
        v_end_date DATE;
    BEGIN
        IF p_expiry_days IS NOT NULL THEN
            v_alert_days := p_expiry_days;
        ELSE
            SELECT value INTO v_val FROM public.system_settings WHERE key = 'invoice_material_expiry_alert_days';
            IF v_val IS NOT NULL THEN
                v_alert_days := COALESCE((v_val#>>'{}')::INT, 30);
            END IF;
        END IF;

        v_start_date := COALESCE(p_from_date, CURRENT_DATE);
        v_end_date := COALESCE(p_to_date, v_start_date);

        RETURN QUERY
        WITH locs AS (
            SELECT cl.category, cl.location FROM category_locations cl
        ),
        lots_summary AS (
            SELECT 
                ml.material_code,
                COUNT(*)::INT as lot_cnt,
                MIN(ml.expiry_date) as min_exp,
                STRING_AGG(DISTINCT ml.grade, ', ') FILTER (WHERE ml.grade IS NOT NULL AND ml.grade != '') as lot_grds
            FROM material_lots ml
            GROUP BY ml.material_code
        ),
        prior_purchases AS (
            SELECT 
                ii.material as mat_code,
                COALESCE(SUM(ii.quantity), 0) as prior_purchased
            FROM invoice_items ii
            JOIN invoices i ON i.id = ii.invoice_id
            WHERE i.date < v_start_date
            GROUP BY ii.material
        ),
        prior_transfers AS (
            SELECT 
                t.code as mat_code,
                COALESCE(SUM(t.outward), 0) as prior_out,
                COALESCE(SUM(t.return_units), 0) as prior_ret
            FROM transfers t
            WHERE t.date < v_start_date
            GROUP BY t.code
        ),
        prior_adjustments AS (
            SELECT 
                sa.material_code as mat_code,
                COALESCE(SUM(CASE WHEN LOWER(TRIM(COALESCE(sa.operation, ''))) = 'subtract' THEN -sa.amount ELSE sa.amount END), 0) as prior_adj
            FROM stock_adjustments sa
            WHERE sa.created_at::date < v_start_date
            GROUP BY sa.material_code
        ),
        curr_purchases AS (
            SELECT 
                ii.material as mat_code,
                COALESCE(SUM(ii.quantity), 0) as total_purchased
            FROM invoice_items ii
            JOIN invoices i ON i.id = ii.invoice_id
            WHERE i.date >= v_start_date AND i.date <= v_end_date
            GROUP BY ii.material
        ),
        curr_transfers AS (
            SELECT 
                t.code as mat_code,
                COALESCE(SUM(t.outward), 0) as total_out,
                COALESCE(SUM(t.return_units), 0) as total_ret
            FROM transfers t
            WHERE t.date >= v_start_date AND t.date <= v_end_date
            GROUP BY t.code
        ),
        curr_adjustments AS (
            SELECT 
                sa.material_code as mat_code,
                COALESCE(SUM(CASE WHEN LOWER(TRIM(COALESCE(sa.operation, ''))) = 'subtract' THEN -sa.amount ELSE sa.amount END), 0) as total_adj
            FROM stock_adjustments sa
            WHERE sa.created_at::date >= v_start_date AND sa.created_at::date <= v_end_date
            GROUP BY sa.material_code
        )
        SELECT 
            m.id,
            m.material_code,
            m.description,
            COALESCE(m.category, 'General') as category,
            COALESCE(NULLIF(m.grade, ''), ls.lot_grds, '-') as grade,
            ROUND(
                (COALESCE(m.opening_stock, 0) 
                 + COALESCE(pp.prior_purchased, 0) 
                 - COALESCE(pt.prior_out, 0) 
                 + COALESCE(pt.prior_ret, 0)
                 + COALESCE(pa.prior_adj, 0))::NUMERIC, 
                3
            ) as opening_stock,
            ROUND(COALESCE(cp.total_purchased, 0)::NUMERIC, 3) as purchased,
            ROUND(COALESCE(ct.total_out, 0)::NUMERIC, 3) as transfer_out,
            ROUND(COALESCE(ct.total_ret, 0)::NUMERIC, 3) as return_in,
            ROUND(
                (
                    (COALESCE(m.opening_stock, 0) 
                     + COALESCE(pp.prior_purchased, 0) 
                     - COALESCE(pt.prior_out, 0) 
                     + COALESCE(pt.prior_ret, 0)
                     + COALESCE(pa.prior_adj, 0))
                    + COALESCE(cp.total_purchased, 0)
                    - COALESCE(ct.total_out, 0)
                    + COALESCE(ct.total_ret, 0)
                    + COALESCE(ca.total_adj, 0)
                )::NUMERIC, 
                3
            ) as closing_stock,
            COALESCE(l.location, '—') as shelves_bin,
            m.reorder_level,
            m.unit,
            COALESCE(ls.lot_cnt, CASE WHEN m.lot_no IS NOT NULL AND m.lot_no != '' THEN 1 ELSE 0 END)::INT as lot_count,
            COALESCE(ls.min_exp, m.expiry_date) as earliest_expiry,
            public.get_material_vendor(m.material_code, m.description) as vendor_name
        FROM materials m
        LEFT JOIN locs l ON l.category = m.category
        LEFT JOIN lots_summary ls ON ls.material_code = m.material_code
        LEFT JOIN prior_purchases pp ON pp.mat_code = m.material_code
        LEFT JOIN prior_transfers pt ON pt.mat_code = m.material_code
        LEFT JOIN prior_adjustments pa ON pa.mat_code = m.material_code
        LEFT JOIN curr_purchases cp ON cp.mat_code = m.material_code
        LEFT JOIN curr_transfers ct ON ct.mat_code = m.material_code
        LEFT JOIN curr_adjustments ca ON ca.mat_code = m.material_code
        WHERE (
            p_search IS NULL OR TRIM(p_search) = '' OR
            m.material_code ILIKE '%' || TRIM(p_search) || '%' OR
            m.description ILIKE '%' || TRIM(p_search) || '%' OR
            public.get_material_vendor(m.material_code, m.description) ILIKE '%' || TRIM(p_search) || '%' OR
            EXISTS (
                SELECT 1 FROM material_lots ml_s 
                WHERE ml_s.material_code = m.material_code 
                  AND ml_s.lot_no ILIKE '%' || TRIM(p_search) || '%'
            )
        )
        AND (
            p_category IS NULL OR TRIM(p_category) = '' OR p_category = 'All' OR 
            m.category = TRIM(p_category)
        )
        AND (
            p_grade IS NULL OR TRIM(p_grade) = '' OR p_grade = 'All' OR 
            m.grade ILIKE TRIM(p_grade) OR 
            EXISTS (SELECT 1 FROM material_lots ml_g WHERE ml_g.material_code = m.material_code AND ml_g.grade ILIKE TRIM(p_grade))
        )
        AND (
            p_status IS NULL OR p_status = 'all' OR
            (p_status = 'reorder' AND m.quantity <= m.reorder_level AND m.quantity > 0) OR
            (p_status = 'out_of_stock' AND m.quantity <= 0.0001) OR
            (p_status = 'expiring' AND (
                (m.expiry_date IS NOT NULL AND m.expiry_date <= CURRENT_DATE + (v_alert_days || ' days')::INTERVAL AND m.expiry_date >= CURRENT_DATE) OR
                EXISTS (
                    SELECT 1 FROM material_lots ml_e 
                    WHERE ml_e.material_code = m.material_code 
                      AND ml_e.expiry_date IS NOT NULL 
                      AND ml_e.expiry_date <= CURRENT_DATE + (v_alert_days || ' days')::INTERVAL 
                      AND ml_e.expiry_date >= CURRENT_DATE
                )
            ))
        )
        ORDER BY m.material_code ASC
        LIMIT p_limit OFFSET p_offset;
    END;
$function$;

