-- Returns the matching order lines and their dashboard statistics.
CREATE OR REPLACE FUNCTION public.get_sale_order_summary (
    p_start_date DATE DEFAULT NULL,
    p_end_date DATE DEFAULT NULL,
    p_product_category TEXT DEFAULT NULL,
    p_gender TEXT DEFAULT NULL,
    p_order_status TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'order_date'
) RETURNS JSONB AS $$
DECLARE
    v_sort_by TEXT := COALESCE(p_sort_by, 'order_date');
    v_result JSONB;
BEGIN
    IF p_start_date > p_end_date THEN
        RAISE EXCEPTION 'Start date must not be later than end date.';
    END IF;

    IF p_product_category IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM public.product AS p
        WHERE p.product_type = p_product_category
    ) THEN
        RAISE EXCEPTION 'Please select a valid product category.';
    END IF;

    IF p_gender NOT IN ('M', 'F') THEN
        RAISE EXCEPTION 'Please select a valid gender.';
    END IF;

    IF p_order_status NOT IN ('COMPLETED', 'PACKING', 'CANCELLED') THEN
        RAISE EXCEPTION 'Please select a valid order status.';
    END IF;

    IF v_sort_by NOT IN ('order_date', 'total_amount', 'customer_name', 'status') THEN
        RAISE EXCEPTION 'Please select a valid sort option.';
    END IF;

    WITH matching_items AS (
        SELECT soi.id AS item_id, so.id AS order_id, so.order_datetime AS order_date,
            m.id AS member_id, m.username AS customer_name, m.gender,
            p.name AS product_name, p.product_type AS product_category,
            soi.quantity, p.unit_price, soi.quantity * p.unit_price AS total_amount,
            so.status
        FROM public.sale_order AS so
        JOIN public.member AS m ON m.id = so.member_id
        JOIN public.sale_order_item AS soi ON soi.sale_order_id = so.id
        JOIN public.product AS p ON p.id = soi.product_id
        WHERE (p_start_date IS NULL OR so.order_datetime >= p_start_date)
            AND (p_end_date IS NULL OR so.order_datetime < p_end_date + INTERVAL '1 day')
            AND (p_product_category IS NULL OR p.product_type = p_product_category)
            AND (p_gender IS NULL OR m.gender = p_gender)
            AND (p_order_status IS NULL OR so.status = p_order_status)
    ), completed_orders AS (
        -- Average the completed order totals instead off   the individual lines.
        SELECT mi.order_id, SUM(mi.total_amount) AS order_total
        FROM matching_items AS mi
        WHERE mi.status = 'COMPLETED'
        GROUP BY mi.order_id
    ), details AS (
        SELECT COALESCE(JSONB_AGG(
            TO_JSONB(mi) - 'item_id' - 'member_id'
            ORDER BY
                CASE WHEN v_sort_by = 'order_date' THEN mi.order_date END DESC,
                CASE WHEN v_sort_by = 'total_amount' THEN mi.total_amount END DESC,
                CASE WHEN v_sort_by = 'customer_name' THEN mi.customer_name END ASC,
                CASE WHEN v_sort_by = 'status' THEN mi.status END ASC,
                mi.order_id, mi.item_id
        ), '[]'::JSONB) AS rows,
            COUNT(DISTINCT mi.order_id) AS total_orders,
            COUNT(DISTINCT mi.member_id) AS total_customers
        FROM matching_items AS mi
    ), monetary_summary AS (
        SELECT COALESCE(SUM(co.order_total), 0) AS total_revenue,
            COALESCE(AVG(co.order_total), 0) AS average_order_value
        FROM completed_orders AS co
    )
    SELECT JSONB_BUILD_OBJECT(
        'rows', d.rows,
        'summary', JSONB_BUILD_OBJECT(
            'total_orders', d.total_orders,
            'total_revenue', ms.total_revenue,
            'total_customers', d.total_customers,
            'average_order_value', ms.average_order_value
        )
    ) INTO v_result
    FROM details AS d
    CROSS JOIN monetary_summary AS ms;

    RETURN v_result;
END;
$$ LANGUAGE PLPGSQL;
