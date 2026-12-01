-- ============================================================================
-- Migration 21: Accurate Live Stock & Consistent Admin/Management Reports
-- Ensures Management (Live Stock, Reorder, Out of Stock) and Admin
-- (Materials Live Summary, Daily Stock, Reorder, Out of Stock) all use the
-- exact live warehouse stock (`materials.quantity`) without adding historical
-- unconsumed department transfers on top of warehouse stock.
-- ============================================================================

-- 1. Fix get_owner_admin_live_stock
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
                COALESCE(SUM(t.outward - t.return_units), 0)::NUMERIC as tot_trf,
                MAX(COALESCE(t.created_at, t.date::timestamp with time zone)) as max_trf_at
            FROM public.transfers t
            GROUP BY t.code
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
            0::NUMERIC as tea_stock,
            0::NUMERIC as chocolate_stock,
            0::NUMERIC as other_stock,
            0::NUMERIC as store_house_stock,
            ROUND(COALESCE(ts.tot_trf, 0)::NUMERIC, 3) as total_transferred,
            ROUND(COALESCE(m.quantity, 0)::NUMERIC, 3) as total_system_stock,
            GREATEST(m.last_updated, ts.max_trf_at, invs.max_inv_at) as last_transaction_at
        FROM public.materials m
        LEFT JOIN trf_summary ts ON ts.code = m.material_code
        LEFT JOIN inv_summary invs ON invs.code = m.material_code
        WHERE (
            p_search IS NULL OR TRIM(p_search) = '' OR
            m.material_code ILIKE '%' || TRIM(p_search) || '%' OR
            m.description ILIKE '%' || TRIM(p_search) || '%' OR
            m.category ILIKE '%' || TRIM(p_search) || '%'
        )
        ORDER BY 
            COALESCE(m.quantity, 0) DESC,
            m.material_code ASC;
    END;
$function$;

-- 2. Fix get_owner_reorder_report
CREATE OR REPLACE FUNCTION public.get_owner_reorder_report(
    p_department text DEFAULT NULL::text,
    p_search text DEFAULT NULL::text,
    p_status text DEFAULT NULL::text
)
 RETURNS TABLE(
    material_code text,
    description text,
    category text,
    unit text,
    department text,
    current_stock numeric,
    admin_stock numeric,
    tea_stock numeric,
    chocolate_stock numeric,
    total_business_stock numeric,
    reorder_level numeric,
    deficit numeric,
    suggested_reorder_qty numeric,
    status text,
    last_transaction_at timestamp with time zone,
    urgency text
 )
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
    DECLARE
        v_dept text;
        v_status text;
    BEGIN
        v_dept := UPPER(TRIM(COALESCE(p_department, 'ALL')));
        v_status := UPPER(TRIM(COALESCE(p_status, 'ALL')));

        RETURN QUERY
        WITH trf_summary AS (
            SELECT 
                t.code,
                MAX(COALESCE(t.created_at, t.date::timestamp with time zone)) as max_trf_at,
                COUNT(CASE WHEN UPPER(TRIM(COALESCE(t.department, ''))) = 'TEA' THEN 1 END) as tea_trf_count,
                COUNT(CASE WHEN UPPER(TRIM(COALESCE(t.department, ''))) = 'CHOCOLATE' THEN 1 END) as choc_trf_count
            FROM public.transfers t
            GROUP BY t.code
        ),
        inv_summary AS (
            SELECT 
                ii.material as code,
                MAX(COALESCE(i.created_at, i.date::timestamp with time zone)) as max_inv_at
            FROM public.invoice_items ii
            JOIN public.invoices i ON i.id = ii.invoice_id
            GROUP BY ii.material
        ),
        base_reorders AS (
            SELECT 
                m.material_code,
                m.description,
                COALESCE(m.category, 'General') as category,
                COALESCE(m.unit, 'kg') as unit,
                ROUND(COALESCE(m.quantity, 0)::NUMERIC, 3) as adm_stock,
                0::NUMERIC as t_stock,
                0::NUMERIC as c_stock,
                ROUND(COALESCE(m.quantity, 0)::NUMERIC, 3) as tot_stock,
                COALESCE(m.reorder_level, 0)::NUMERIC as r_level,
                GREATEST(m.last_updated, ts.max_trf_at, invs.max_inv_at) as last_tx,
                COALESCE(ts.tea_trf_count, 0) as tea_count,
                COALESCE(ts.choc_trf_count, 0) as choc_count
            FROM public.materials m
            LEFT JOIN trf_summary ts ON ts.code = m.material_code
            LEFT JOIN inv_summary invs ON invs.code = m.material_code
        ),
        calculated AS (
            SELECT 
                b.material_code,
                b.description,
                b.category,
                b.unit,
                CASE 
                    WHEN v_dept = 'ADMIN' THEN 'Admin Warehouse'
                    WHEN v_dept = 'TEA' THEN 'Tea Department'
                    WHEN v_dept = 'CHOCOLATE' THEN 'Chocolate Department'
                    ELSE 'Admin Warehouse'
                END AS department,
                b.adm_stock AS current_stock,
                b.adm_stock AS admin_stock,
                b.t_stock AS tea_stock,
                b.c_stock AS chocolate_stock,
                b.tot_stock AS total_business_stock,
                b.r_level AS reorder_level,
                ROUND(GREATEST(0, b.r_level - b.adm_stock)::NUMERIC, 3) AS deficit,
                ROUND(GREATEST(0, (b.r_level * 1.5) - b.adm_stock)::NUMERIC, 3) AS suggested_reorder_qty,
                b.last_tx AS last_transaction_at,
                b.tea_count,
                b.choc_count
            FROM base_reorders b
        )
        SELECT 
            c.material_code,
            c.description,
            c.category,
            c.unit,
            c.department,
            c.current_stock,
            c.admin_stock,
            c.tea_stock,
            c.chocolate_stock,
            c.total_business_stock,
            c.reorder_level,
            c.deficit,
            c.suggested_reorder_qty,
            CASE 
                WHEN c.current_stock <= 0.0001 THEN 'OUT_OF_STOCK'
                WHEN c.current_stock < c.reorder_level THEN 'BELOW_REORDER'
                WHEN c.current_stock <= (c.reorder_level * 1.15) THEN 'NEAR_REORDER'
                ELSE 'HEALTHY'
            END AS status,
            c.last_transaction_at,
            CASE 
                WHEN c.current_stock <= 0.0001 THEN 'CRITICAL'
                WHEN c.current_stock < c.reorder_level THEN 'HIGH'
                WHEN c.current_stock <= (c.reorder_level * 1.15) THEN 'MEDIUM'
                ELSE 'LOW'
            END AS urgency
        FROM calculated c
        WHERE (
            v_dept = 'ALL' OR
            v_dept = 'ADMIN' OR
            (v_dept = 'TEA' AND c.tea_count > 0) OR
            (v_dept = 'CHOCOLATE' AND c.choc_count > 0)
        )
        AND (
            p_search IS NULL OR TRIM(p_search) = '' OR
            c.material_code ILIKE '%' || TRIM(p_search) || '%' OR
            c.description ILIKE '%' || TRIM(p_search) || '%' OR
            c.category ILIKE '%' || TRIM(p_search) || '%'
        )
        AND (
            v_status = 'ALL' OR
            (v_status = 'OUT_OF_STOCK' AND c.current_stock <= 0.0001) OR
            (v_status = 'BELOW_REORDER' AND c.current_stock > 0.0001 AND c.current_stock < c.reorder_level) OR
            (v_status = 'NEAR_REORDER' AND c.current_stock >= c.reorder_level AND c.current_stock <= (c.reorder_level * 1.15)) OR
            (v_status = 'HEALTHY' AND c.current_stock > (c.reorder_level * 1.15))
        )
        ORDER BY 
            CASE 
                WHEN c.current_stock <= 0.0001 THEN 1
                WHEN c.current_stock < c.reorder_level THEN 2
                WHEN c.current_stock <= (c.reorder_level * 1.15) THEN 3
                ELSE 4
            END ASC,
            c.deficit DESC,
            c.description ASC;
    END;
$function$;

-- 3. Fix get_owner_out_of_stock_report
CREATE OR REPLACE FUNCTION public.get_owner_out_of_stock_report(
    p_department text DEFAULT NULL::text,
    p_search text DEFAULT NULL::text
)
 RETURNS TABLE(
    material_code text,
    description text,
    category text,
    unit text,
    location text,
    location_stock numeric,
    admin_stock numeric,
    tea_stock numeric,
    chocolate_stock numeric,
    total_business_stock numeric,
    reorder_level numeric,
    last_transaction_at timestamp with time zone,
    status text,
    action_needed text
 )
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
    DECLARE
        v_dept text;
    BEGIN
        v_dept := UPPER(TRIM(COALESCE(p_department, 'ALL')));

        RETURN QUERY
        WITH trf_summary AS (
            SELECT 
                t.code,
                MAX(COALESCE(t.created_at, t.date::timestamp with time zone)) as max_trf_at,
                COUNT(CASE WHEN UPPER(TRIM(COALESCE(t.department, ''))) = 'TEA' THEN 1 END) as tea_trf_count,
                COUNT(CASE WHEN UPPER(TRIM(COALESCE(t.department, ''))) = 'CHOCOLATE' THEN 1 END) as choc_trf_count
            FROM public.transfers t
            GROUP BY t.code
        ),
        inv_summary AS (
            SELECT 
                ii.material as code,
                MAX(COALESCE(i.created_at, i.date::timestamp with time zone)) as max_inv_at
            FROM public.invoice_items ii
            JOIN public.invoices i ON i.id = ii.invoice_id
            GROUP BY ii.material
        ),
        base_stocks AS (
            SELECT 
                m.material_code,
                m.description,
                COALESCE(m.category, 'General') as category,
                COALESCE(m.unit, 'kg') as unit,
                ROUND(COALESCE(m.quantity, 0)::NUMERIC, 3) as adm_stock,
                0::NUMERIC as t_stock,
                0::NUMERIC as c_stock,
                ROUND(COALESCE(m.quantity, 0)::NUMERIC, 3) as tot_stock,
                COALESCE(m.reorder_level, 0)::NUMERIC as r_level,
                GREATEST(m.last_updated, ts.max_trf_at, invs.max_inv_at) as last_tx,
                COALESCE(ts.tea_trf_count, 0) as tea_count,
                COALESCE(ts.choc_trf_count, 0) as choc_count
            FROM public.materials m
            LEFT JOIN trf_summary ts ON ts.code = m.material_code
            LEFT JOIN inv_summary invs ON invs.code = m.material_code
        )
        SELECT 
            b.material_code,
            b.description,
            b.category,
            b.unit,
            CASE 
                WHEN v_dept = 'TEA' THEN 'Tea Department'
                WHEN v_dept = 'CHOCOLATE' THEN 'Chocolate Department'
                ELSE 'Admin Warehouse'
            END AS location,
            b.adm_stock AS location_stock,
            b.adm_stock AS admin_stock,
            b.t_stock AS tea_stock,
            b.c_stock AS chocolate_stock,
            b.tot_stock AS total_business_stock,
            b.r_level AS reorder_level,
            b.last_tx AS last_transaction_at,
            'OUT_OF_STOCK_BUSINESS'::TEXT AS status,
            'Create Purchase Order from Supplier'::TEXT AS action_needed
        FROM base_stocks b
        WHERE b.adm_stock <= 0.0001
        AND (
            v_dept = 'ALL' OR
            v_dept = 'ADMIN' OR
            (v_dept = 'TEA' AND b.tea_count > 0) OR
            (v_dept = 'CHOCOLATE' AND b.choc_count > 0)
        )
        AND (
            p_search IS NULL OR TRIM(p_search) = '' OR
            b.material_code ILIKE '%' || TRIM(p_search) || '%' OR
            b.description ILIKE '%' || TRIM(p_search) || '%' OR
            b.category ILIKE '%' || TRIM(p_search) || '%'
        )
        ORDER BY b.description ASC;
    END;
$function$;

-- 4. Fix get_live_materials_summary so closing_stock always anchors to authoritative materials.quantity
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
        curr_purchases AS (
            SELECT 
                ii.material as mat_code,
                COALESCE(SUM(ii.quantity), 0) as total_purchased
            FROM invoice_items ii
            JOIN invoices i ON i.id = ii.invoice_id
            WHERE i.date >= v_start_date AND i.date <= v_end_date
            GROUP BY ii.material
        ),
        curr_purchase_returns AS (
            SELECT
                pri.material as mat_code,
                COALESCE(SUM(pri.returned_quantity), 0) as total_ret_pur
            FROM purchase_return_items pri
            JOIN purchase_returns pr ON pr.id = pri.return_id
            WHERE pr.return_date >= v_start_date AND pr.return_date <= v_end_date
            GROUP BY pri.material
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
        ),
        after_purchases AS (
            SELECT 
                ii.material as mat_code,
                COALESCE(SUM(ii.quantity), 0) as after_purchased
            FROM invoice_items ii
            JOIN invoices i ON i.id = ii.invoice_id
            WHERE i.date > v_end_date
            GROUP BY ii.material
        ),
        after_purchase_returns AS (
            SELECT
                pri.material as mat_code,
                COALESCE(SUM(pri.returned_quantity), 0) as after_ret_pur
            FROM purchase_return_items pri
            JOIN purchase_returns pr ON pr.id = pri.return_id
            WHERE pr.return_date > v_end_date
            GROUP BY pri.material
        ),
        after_transfers AS (
            SELECT 
                t.code as mat_code,
                COALESCE(SUM(t.outward), 0) as after_out,
                COALESCE(SUM(t.return_units), 0) as after_ret
            FROM transfers t
            WHERE t.date > v_end_date
            GROUP BY t.code
        ),
        after_adjustments AS (
            SELECT 
                sa.material_code as mat_code,
                COALESCE(SUM(CASE WHEN LOWER(TRIM(COALESCE(sa.operation, ''))) = 'subtract' THEN -sa.amount ELSE sa.amount END), 0) as after_adj
            FROM stock_adjustments sa
            WHERE sa.created_at::date > v_end_date
            GROUP BY sa.material_code
        ),
        computed AS (
            SELECT
                m.id,
                m.material_code,
                m.description,
                COALESCE(m.category, 'General') as category,
                COALESCE(NULLIF(m.grade, ''), ls.lot_grds, '-') as grade,
                ROUND(GREATEST(0, COALESCE(cp.total_purchased, 0) - COALESCE(cpr.total_ret_pur, 0))::NUMERIC, 3) as purchased_net,
                ROUND(COALESCE(ct.total_out, 0)::NUMERIC, 3) as transfer_out_val,
                ROUND(COALESCE(ct.total_ret, 0)::NUMERIC, 3) as return_in_val,
                ROUND((
                    COALESCE(m.quantity, 0)
                    - COALESCE(ap.after_purchased, 0)
                    + COALESCE(apr.after_ret_pur, 0)
                    + COALESCE(atrf.after_out, 0)
                    - COALESCE(atrf.after_ret, 0)
                    - COALESCE(aa.after_adj, 0)
                )::NUMERIC, 3) as closing_val,
                ROUND((
                    (
                        COALESCE(m.quantity, 0)
                        - COALESCE(ap.after_purchased, 0)
                        + COALESCE(apr.after_ret_pur, 0)
                        + COALESCE(atrf.after_out, 0)
                        - COALESCE(atrf.after_ret, 0)
                        - COALESCE(aa.after_adj, 0)
                    )
                    - COALESCE(cp.total_purchased, 0)
                    + COALESCE(cpr.total_ret_pur, 0)
                    + COALESCE(ct.total_out, 0)
                    - COALESCE(ct.total_ret, 0)
                    - COALESCE(ca.total_adj, 0)
                )::NUMERIC, 3) as opening_val,
                COALESCE(l.location, '—') as shelves_bin,
                m.reorder_level,
                m.unit,
                COALESCE(ls.lot_cnt, CASE WHEN m.lot_no IS NOT NULL AND m.lot_no != '' THEN 1 ELSE 0 END)::INT as lot_count,
                COALESCE(ls.min_exp, m.expiry_date) as earliest_expiry,
                public.get_material_vendor(m.material_code, m.description) as vendor_name,
                m.quantity as live_qty,
                m.expiry_date as mat_expiry
            FROM materials m
            LEFT JOIN locs l ON l.category = m.category
            LEFT JOIN lots_summary ls ON ls.material_code = m.material_code
            LEFT JOIN curr_purchases cp ON cp.mat_code = m.material_code
            LEFT JOIN curr_purchase_returns cpr ON cpr.mat_code = m.material_code
            LEFT JOIN curr_transfers ct ON ct.mat_code = m.material_code
            LEFT JOIN curr_adjustments ca ON ca.mat_code = m.material_code
            LEFT JOIN after_purchases ap ON ap.mat_code = m.material_code
            LEFT JOIN after_purchase_returns apr ON apr.mat_code = m.material_code
            LEFT JOIN after_transfers atrf ON atrf.mat_code = m.material_code
            LEFT JOIN after_adjustments aa ON aa.mat_code = m.material_code
        )
        SELECT 
            c.id,
            c.material_code,
            c.description,
            c.category,
            c.grade,
            GREATEST(0::NUMERIC, c.opening_val) as opening_stock,
            c.purchased_net as purchased,
            c.transfer_out_val as transfer_out,
            c.return_in_val as return_in,
            GREATEST(0::NUMERIC, c.closing_val) as closing_stock,
            c.shelves_bin,
            c.reorder_level,
            c.unit,
            c.lot_count,
            c.earliest_expiry,
            c.vendor_name
        FROM computed c
        WHERE (
            p_search IS NULL OR TRIM(p_search) = '' OR
            c.material_code ILIKE '%' || TRIM(p_search) || '%' OR
            c.description ILIKE '%' || TRIM(p_search) || '%' OR
            c.vendor_name ILIKE '%' || TRIM(p_search) || '%' OR
            EXISTS (
                SELECT 1 FROM material_lots ml_s 
                WHERE ml_s.material_code = c.material_code 
                  AND ml_s.lot_no ILIKE '%' || TRIM(p_search) || '%'
            )
        )
        AND (
            p_category IS NULL OR TRIM(p_category) = '' OR p_category = 'All' OR 
            c.category = TRIM(p_category)
        )
        AND (
            p_grade IS NULL OR TRIM(p_grade) = '' OR p_grade = 'All' OR 
            c.grade ILIKE TRIM(p_grade) OR 
            EXISTS (SELECT 1 FROM material_lots ml_g WHERE ml_g.material_code = c.material_code AND ml_g.grade ILIKE TRIM(p_grade))
        )
        AND (
            p_status IS NULL OR p_status = 'all' OR
            (p_status = 'reorder' AND c.live_qty <= c.reorder_level AND c.live_qty > 0) OR
            (p_status = 'out_of_stock' AND c.live_qty <= 0.0001) OR
            (p_status = 'expiring' AND (
                (c.mat_expiry IS NOT NULL AND c.mat_expiry <= CURRENT_DATE + (v_alert_days || ' days')::INTERVAL AND c.mat_expiry >= CURRENT_DATE) OR
                EXISTS (
                    SELECT 1 FROM material_lots ml_e 
                    WHERE ml_e.material_code = c.material_code 
                      AND ml_e.expiry_date IS NOT NULL 
                      AND ml_e.expiry_date <= CURRENT_DATE + (v_alert_days || ' days')::INTERVAL 
                      AND ml_e.expiry_date >= CURRENT_DATE
                )
            ))
        )
        ORDER BY c.material_code ASC
        LIMIT p_limit OFFSET p_offset;
    END;
$function$;

GRANT EXECUTE ON FUNCTION public.get_owner_admin_live_stock(text) TO authenticated, anon, service_role;
GRANT EXECUTE ON FUNCTION public.get_owner_reorder_report(text, text, text) TO authenticated, anon, service_role;
GRANT EXECUTE ON FUNCTION public.get_owner_out_of_stock_report(text, text) TO authenticated, anon, service_role;
GRANT EXECUTE ON FUNCTION public.get_live_materials_summary(text, text, text, text, date, date, integer, integer, integer) TO authenticated, anon, service_role;

-- 5. Fix get_mur_report (Material Utilization Report) to include stock_adjustments, purchase_return_items,
--    and CTC-BULK direct tea consumption, eliminating negative opening stock anomalies.
CREATE OR REPLACE FUNCTION public.get_mur_report(p_start_date date, p_end_date date, p_category text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
DECLARE
    v_mat RECORD;
    v_current_stock NUMERIC(15, 3);
    v_in_purchased NUMERIC(15, 3);
    v_in_ret_pur NUMERIC(15, 3);
    v_in_transferred NUMERIC(15, 3);
    v_in_returned NUMERIC(15, 3);
    v_in_dispatched NUMERIC(15, 3);
    v_in_adj NUMERIC(15, 3);
    v_in_tea_direct NUMERIC(15, 3);
    v_in_used NUMERIC(15, 3);
    
    v_after_purchased NUMERIC(15, 3);
    v_after_ret_pur NUMERIC(15, 3);
    v_after_transferred NUMERIC(15, 3);
    v_after_dispatched NUMERIC(15, 3);
    v_after_adj NUMERIC(15, 3);
    v_after_tea_direct NUMERIC(15, 3);
    v_after_used NUMERIC(15, 3);
    
    v_period_closing NUMERIC(15, 3);
    v_period_opening NUMERIC(15, 3);
    v_util_pct NUMERIC(5, 1);
    
    v_loc_map JSONB := '{}'::JSONB;
    v_shelf_loc TEXT;
    v_results JSONB := '[]'::JSONB;
BEGIN
    SELECT jsonb_object_agg(category, location) INTO v_loc_map FROM category_locations;
    IF v_loc_map IS NULL THEN v_loc_map := '{}'::JSONB; END IF;

    FOR v_mat IN
        SELECT DISTINCT material_code, description, unit, category
        FROM materials
        WHERE (p_category IS NULL OR p_category = '' OR category = p_category)
        ORDER BY material_code
    LOOP
        SELECT COALESCE(SUM(quantity), 0)
        INTO v_current_stock
        FROM materials
        WHERE material_code = v_mat.material_code;

        SELECT COALESCE(SUM(ii.quantity), 0)
        INTO v_in_purchased
        FROM invoice_items ii
        JOIN invoices i ON ii.invoice_id = i.id
        WHERE ii.material = v_mat.material_code
          AND i.date BETWEEN p_start_date AND p_end_date;

        SELECT COALESCE(SUM(pri.returned_quantity), 0)
        INTO v_in_ret_pur
        FROM purchase_return_items pri
        JOIN purchase_returns pr ON pr.id = pri.return_id
        WHERE pri.material = v_mat.material_code
          AND pr.return_date BETWEEN p_start_date AND p_end_date;

        v_in_purchased := GREATEST(0, v_in_purchased - v_in_ret_pur);

        SELECT COALESCE(SUM(outward), 0), COALESCE(SUM(return_units), 0)
        INTO v_in_transferred, v_in_returned
        FROM transfers
        WHERE code = v_mat.material_code
          AND date BETWEEN p_start_date AND p_end_date;

        SELECT COALESCE(SUM(quantity), 0)
        INTO v_in_dispatched
        FROM dispatches
        WHERE material_code = v_mat.material_code
          AND date BETWEEN p_start_date AND p_end_date;

        SELECT COALESCE(SUM(CASE WHEN LOWER(TRIM(COALESCE(operation, ''))) = 'subtract' THEN amount ELSE -amount END), 0)
        INTO v_in_adj
        FROM stock_adjustments
        WHERE material_code = v_mat.material_code
          AND created_at::date BETWEEN p_start_date AND p_end_date;

        v_in_tea_direct := 0;
        IF v_mat.material_code = 'CTC-BULK' THEN
            SELECT COALESCE(SUM(consumed_qty), 0)
            INTO v_in_tea_direct
            FROM tea_consumption_ledger
            WHERE material_code = 'CTC-BULK'
              AND date BETWEEN p_start_date AND p_end_date;
        END IF;

        v_in_used := (v_in_transferred + v_in_dispatched + v_in_adj + v_in_tea_direct) - v_in_returned;

        SELECT COALESCE(SUM(ii.quantity), 0)
        INTO v_after_purchased
        FROM invoice_items ii
        JOIN invoices i ON ii.invoice_id = i.id
        WHERE ii.material = v_mat.material_code
          AND i.date > p_end_date;

        SELECT COALESCE(SUM(pri.returned_quantity), 0)
        INTO v_after_ret_pur
        FROM purchase_return_items pri
        JOIN purchase_returns pr ON pr.id = pri.return_id
        WHERE pri.material = v_mat.material_code
          AND pr.return_date > p_end_date;

        v_after_purchased := v_after_purchased - v_after_ret_pur;

        SELECT COALESCE(SUM(outward - return_units), 0)
        INTO v_after_transferred
        FROM transfers
        WHERE code = v_mat.material_code
          AND date > p_end_date;

        SELECT COALESCE(SUM(quantity), 0)
        INTO v_after_dispatched
        FROM dispatches
        WHERE material_code = v_mat.material_code
          AND date > p_end_date;

        SELECT COALESCE(SUM(CASE WHEN LOWER(TRIM(COALESCE(operation, ''))) = 'subtract' THEN amount ELSE -amount END), 0)
        INTO v_after_adj
        FROM stock_adjustments
        WHERE material_code = v_mat.material_code
          AND created_at::date > p_end_date;

        v_after_tea_direct := 0;
        IF v_mat.material_code = 'CTC-BULK' THEN
            SELECT COALESCE(SUM(consumed_qty), 0)
            INTO v_after_tea_direct
            FROM tea_consumption_ledger
            WHERE material_code = 'CTC-BULK'
              AND date > p_end_date;
        END IF;

        v_after_used := v_after_transferred + v_after_dispatched + v_after_adj + v_after_tea_direct;

        v_period_closing := GREATEST(0, v_current_stock + v_after_used - v_after_purchased);
        v_period_opening := GREATEST(0, v_period_closing + v_in_used - v_in_purchased);

        IF (v_period_opening + v_in_purchased) > 0 AND v_in_used > 0 THEN
            v_util_pct := LEAST(100.0, GREATEST(0.0, ROUND((v_in_used / (v_period_opening + v_in_purchased) * 100.0)::NUMERIC, 1)));
        ELSE
            v_util_pct := 0.0;
        END IF;

        v_shelf_loc := COALESCE(v_loc_map->>v_mat.category, 'Not Assigned');

        v_results := v_results || jsonb_build_object(
            'code', v_mat.material_code,
            'description', v_mat.description,
            'category', COALESCE(v_mat.category, 'Uncategorized'),
            'unit', v_mat.unit,
            'shelf_location', v_shelf_loc,
            'opening', v_period_opening,
            'purchased', v_in_purchased,
            'used', v_in_used,
            'closing', v_period_closing,
            'utilization_percent', v_util_pct
        );
    END LOOP;

    RETURN v_results;
END;
$function$;

GRANT EXECUTE ON FUNCTION public.get_mur_report(date, date, text) TO authenticated, anon, service_role;
