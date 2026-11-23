-- ====================================================================
-- 16_tea_lot_number_and_fifo.sql
-- Adds lot_no to tea_consumption_ledger and tea_store_house_ledger
-- Implements FIFO lot retrieval for Tea department materials
-- ====================================================================

-- 1. Add lot_no column to tea_consumption_ledger & tea_store_house_ledger
ALTER TABLE public.tea_consumption_ledger ADD COLUMN IF NOT EXISTS lot_no TEXT;
ALTER TABLE public.tea_store_house_ledger ADD COLUMN IF NOT EXISTS lot_no TEXT;

-- 2. Function to fetch available lots for a Tea material in strict FIFO order (Oldest first)
CREATE OR REPLACE FUNCTION public.get_tea_material_fifo_lots(p_material_code TEXT)
RETURNS TABLE (
    transfer_id BIGINT,
    lot_no TEXT,
    received_date DATE,
    received_at TIMESTAMPTZ,
    transferred_qty NUMERIC(15, 3),
    consumed_qty NUMERIC(15, 3),
    available_qty NUMERIC(15, 3),
    uom TEXT,
    vendor_name TEXT,
    is_oldest_fifo BOOLEAN
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
    RETURN QUERY
    WITH rcvd AS (
        SELECT 
            t.id,
            COALESCE(NULLIF(TRIM(t.lot_no), ''), 'LOT-' || TO_CHAR(t.date, 'DDD')) as lot,
            t.date as r_date,
            t.created_at as r_created_at,
            (t.outward - t.return_units) as net_in,
            COALESCE(t.units, 'kg') as unit_val,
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
END;
$$;

