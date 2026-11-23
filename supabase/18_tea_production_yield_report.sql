-- ====================================================================
-- Benchmark MMS - Migration 18: Tea Production & Yield Reconciliation
-- Authoritative Server Function linking Tea Consumption with Storage Batches
-- Matching Strategy: Option A (By Day of the Year Lot / Batch Number)
-- ====================================================================

-- 1. Helper to extract packet weight in KG from description or UOM
CREATE OR REPLACE FUNCTION public.calculate_tea_packet_weight_kg(p_desc TEXT, p_uom TEXT)
RETURNS NUMERIC AS $$
DECLARE
  v_num TEXT;
BEGIN
  IF p_uom IS NOT NULL AND LOWER(TRIM(p_uom)) = 'kg' AND NOT (COALESCE(p_desc, '') ~* '(?:gm|gms|g|gram|grams)') THEN
    RETURN 1.0;
  END IF;

  -- 1A. Gram extraction (e.g. 250 GM, 500GMS, 100g)
  v_num := regexp_substr(COALESCE(p_desc, ''), '([0-9]+(?:\.[0-9]+)?)\s*(?:gm|gms|g|gram|grams)', 1, 1, 'i', 1);
  IF v_num IS NOT NULL AND TRIM(v_num) != '' THEN
    RETURN (v_num::NUMERIC) / 1000.0;
  END IF;

  -- 1B. Kilogram extraction (e.g. 1 KG, 2 KGS)
  v_num := regexp_substr(COALESCE(p_desc, ''), '([0-9]+(?:\.[0-9]+)?)\s*(?:kg|kgs)', 1, 1, 'i', 1);
  IF v_num IS NOT NULL AND TRIM(v_num) != '' THEN
    RETURN v_num::NUMERIC;
  END IF;

  -- Default fallback
  RETURN 1.0;
EXCEPTION WHEN OTHERS THEN
  RETURN 1.0;
END;
$$ LANGUAGE plpgsql IMMUTABLE;

-- 2. Backfill historical records in tea_consumption_ledger missing lot_no
UPDATE public.tea_consumption_ledger
SET lot_no = TO_CHAR(date, 'DDD')
WHERE (lot_no IS NULL OR TRIM(lot_no) = '') AND date IS NOT NULL;

-- 3. Seed Tea finished goods into storage_products if not already registered
INSERT INTO public.storage_products (product_code, product_name, uom, grade, category, created_at, updated_at)
SELECT src.code, src.name, src.uom, 'STANDARD', 'TEA', NOW(), NOW()
FROM (
  VALUES
    ('2021', 'PREMIX TEA - 250 GM', 'PKT'),
    ('2020', 'PREMIX TEA - L 500GMS', 'PKT'),
    ('3001', 'PREMIX TEA -L 500GMS', 'PKT'),
    ('3002', 'PREMIX TEA -L 250GMS', 'PKT'),
    ('3003', 'PREMIX TEA- GLG 500GMS', 'PKT'),
    ('3004', 'PREMIX TEA- GLG 250GMS', 'PKT'),
    ('1', 'LIME TEA', 'PKT')
) AS src(code, name, uom)
WHERE NOT EXISTS (
  SELECT 1 FROM public.storage_products sp
  WHERE LOWER(TRIM(sp.product_code)) = LOWER(TRIM(src.code))
     OR LOWER(TRIM(sp.product_name)) = LOWER(TRIM(src.name))
);

-- 4. Authoritative RPC function: get_tea_production_yield_report
CREATE OR REPLACE FUNCTION public.get_tea_production_yield_report(
  p_from_date DATE DEFAULT NULL,
  p_to_date DATE DEFAULT NULL,
  p_lot_no TEXT DEFAULT NULL
)
RETURNS TABLE (
  lot_no TEXT,
  production_date DATE,
  shifts TEXT[],
  total_input_kg NUMERIC,
  total_output_packets NUMERIC,
  total_output_kg NUMERIC,
  variance_kg NUMERIC,
  yield_percentage NUMERIC,
  status TEXT,
  consumed_items JSONB,
  storage_batches JSONB
) AS $$
BEGIN
  RETURN QUERY
  WITH distinct_lots AS (
    SELECT DISTINCT TRIM(tcl.lot_no) AS lot_no
    FROM public.tea_consumption_ledger tcl
    WHERE tcl.lot_no IS NOT NULL AND TRIM(tcl.lot_no) != ''
      AND (p_lot_no IS NULL OR TRIM(tcl.lot_no) = TRIM(p_lot_no))
      AND (p_from_date IS NULL OR tcl.date >= p_from_date)
      AND (p_to_date IS NULL OR tcl.date <= p_to_date)
    UNION
    SELECT DISTINCT TRIM(b.batch_no) AS lot_no
    FROM public.batches b
    WHERE (b.department ILIKE '%tea%' OR b.category = 'TEA')
      AND b.batch_no IS NOT NULL AND TRIM(b.batch_no) != ''
      AND (p_lot_no IS NULL OR TRIM(b.batch_no) = TRIM(p_lot_no))
      AND (p_from_date IS NULL OR b.batch_date >= p_from_date)
      AND (p_to_date IS NULL OR b.batch_date <= p_to_date)
  ),
  consumed_agg AS (
    SELECT
      TRIM(tcl.lot_no) AS lot_no,
      MIN(tcl.date) AS min_date,
      COALESCE(SUM(tcl.consumed_qty), 0) AS total_input_kg,
      ARRAY_REMOVE(ARRAY_AGG(DISTINCT tcl.shift), NULL) AS shifts,
      jsonb_agg(
        jsonb_build_object(
          'id', tcl.id,
          'date', tcl.date,
          'material_code', tcl.material_code,
          'description', tcl.description,
          'tea_type', tcl.tea_type,
          'consumed_qty', tcl.consumed_qty,
          'unit', tcl.unit,
          'shift', tcl.shift,
          'operator_name', tcl.operator_name,
          'notes', tcl.notes
        ) ORDER BY tcl.date, tcl.id
      ) AS consumed_items
    FROM public.tea_consumption_ledger tcl
    WHERE tcl.lot_no IS NOT NULL AND TRIM(tcl.lot_no) != ''
      AND (p_lot_no IS NULL OR TRIM(tcl.lot_no) = TRIM(p_lot_no))
      AND (p_from_date IS NULL OR tcl.date >= p_from_date)
      AND (p_to_date IS NULL OR tcl.date <= p_to_date)
    GROUP BY TRIM(tcl.lot_no)
  ),
  batches_agg AS (
    SELECT
      TRIM(b.batch_no) AS lot_no,
      MIN(b.batch_date) AS min_batch_date,
      COALESCE(SUM(b.received_quantity), 0) AS total_output_packets,
      COALESCE(SUM(
        b.received_quantity * public.calculate_tea_packet_weight_kg(b.description, b.uom)
      ), 0) AS total_output_kg,
      jsonb_agg(
        jsonb_build_object(
          'id', b.id,
          'batch_no', b.batch_no,
          'material_code', b.material_code,
          'description', b.description,
          'received_quantity', b.received_quantity,
          'available_quantity', b.available_quantity,
          'uom', b.uom,
          'unit_weight_kg', public.calculate_tea_packet_weight_kg(b.description, b.uom),
          'total_weight_kg', ROUND(b.received_quantity * public.calculate_tea_packet_weight_kg(b.description, b.uom), 3),
          'rack_location', b.rack_location,
          'batch_date', b.batch_date
        ) ORDER BY b.id
      ) AS storage_batches
    FROM public.batches b
    WHERE (b.department ILIKE '%tea%' OR b.category = 'TEA')
      AND b.batch_no IS NOT NULL AND TRIM(b.batch_no) != ''
      AND (p_lot_no IS NULL OR TRIM(b.batch_no) = TRIM(p_lot_no))
      AND (p_from_date IS NULL OR b.batch_date >= p_from_date)
      AND (p_to_date IS NULL OR b.batch_date <= p_to_date)
    GROUP BY TRIM(b.batch_no)
  )
  SELECT
    dl.lot_no,
    COALESCE(ca.min_date, ba.min_batch_date) AS production_date,
    COALESCE(ca.shifts, ARRAY['Day Shift']::TEXT[]) AS shifts,
    ROUND(COALESCE(ca.total_input_kg, 0), 3) AS total_input_kg,
    ROUND(COALESCE(ba.total_output_packets, 0), 3) AS total_output_packets,
    ROUND(COALESCE(ba.total_output_kg, 0), 3) AS total_output_kg,
    ROUND(COALESCE(ca.total_input_kg, 0) - COALESCE(ba.total_output_kg, 0), 3) AS variance_kg,
    CASE
      WHEN COALESCE(ca.total_input_kg, 0) > 0
        THEN ROUND((COALESCE(ba.total_output_kg, 0) / ca.total_input_kg) * 100.0, 2)
      ELSE 0.0
    END AS yield_percentage,
    CASE
      WHEN COALESCE(ca.total_input_kg, 0) > 0 AND COALESCE(ba.total_output_kg, 0) = 0
        THEN 'PENDING_PACKAGING'
      WHEN COALESCE(ca.total_input_kg, 0) = 0 AND COALESCE(ba.total_output_kg, 0) > 0
        THEN 'UNMATCHED_STORAGE'
      WHEN (COALESCE(ba.total_output_kg, 0) / NULLIF(ca.total_input_kg, 0)) * 100.0 < 90.0
        THEN 'HIGH_LOSS'
      ELSE 'RECONCILED'
    END AS status,
    COALESCE(ca.consumed_items, '[]'::jsonb) AS consumed_items,
    COALESCE(ba.storage_batches, '[]'::jsonb) AS storage_batches
  FROM distinct_lots dl
  LEFT JOIN consumed_agg ca ON dl.lot_no = ca.lot_no
  LEFT JOIN batches_agg ba ON dl.lot_no = ba.lot_no
  ORDER BY production_date DESC NULLS LAST, dl.lot_no DESC;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;
