-- ============================================
-- GET_SALE_ORDER_SUMMARY FUNCTION TESTS
-- ============================================
-- Fixture rows are rolled back. SERIAL sequence values are not rolled back.

BEGIN;

DO $$
DECLARE
    v_suffix TEXT := txid_current()::TEXT;
    v_category TEXT := 'summary_' || v_suffix;
    v_male INTEGER;
    v_female INTEGER;
    v_main INTEGER;
    v_other INTEGER;
    v_empty_product INTEGER;
    v_start_order INTEGER;
    v_late_order INTEGER;
    v_packing_order INTEGER;
    v_cancelled_order INTEGER;
    v_before_order INTEGER;
    v_after_order INTEGER;
    v_itemless_order INTEGER;
    v_day DATE := DATE '2099-06-15';
    v_default JSONB;
    v_day_result JSONB;
    v_category_result JSONB;
    v_result JSONB;
    v_actual JSONB;
    v_test RECORD;
    v_state TEXT;
    v_message TEXT;
    v_passed INTEGER := 0;
    v_failed INTEGER := 0;
BEGIN
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('summary_a_' || v_suffix, 'summary_a_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'M')
    RETURNING id INTO v_male;

    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('summary_b_' || v_suffix, 'summary_b_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'F')
    RETURNING id INTO v_female;

    INSERT INTO public.product (name, unit_price, product_type)
    VALUES ('Summary Test Main', 10, v_category) RETURNING id INTO v_main;
    INSERT INTO public.product (name, unit_price, product_type)
    VALUES ('Summary Test Other', 20, v_category || '_other') RETURNING id INTO v_other;
    INSERT INTO public.product (name, unit_price, product_type)
    VALUES ('Summary Test Empty', 1, v_category || '_empty') RETURNING id INTO v_empty_product;

    INSERT INTO public.sale_order (member_id, order_datetime, status)
    VALUES (v_male, v_day, 'COMPLETED') RETURNING id INTO v_start_order;
    INSERT INTO public.sale_order (member_id, order_datetime, status)
    VALUES (v_male, v_day + TIME '23:59:59.999999', 'COMPLETED') RETURNING id INTO v_late_order;
    INSERT INTO public.sale_order (member_id, order_datetime, status)
    VALUES (v_female, v_day + TIME '23:59:59.999999', 'PACKING') RETURNING id INTO v_packing_order;
    INSERT INTO public.sale_order (member_id, order_datetime, status)
    VALUES (v_female, v_day + TIME '12:00', 'CANCELLED') RETURNING id INTO v_cancelled_order;
    INSERT INTO public.sale_order (member_id, order_datetime, status)
    VALUES (v_male, v_day - INTERVAL '1 microsecond', 'COMPLETED') RETURNING id INTO v_before_order;
    INSERT INTO public.sale_order (member_id, order_datetime, status)
    VALUES (v_male, v_day + 1, 'COMPLETED') RETURNING id INTO v_after_order;
    INSERT INTO public.sale_order (member_id, order_datetime, status)
    VALUES (v_male, v_day, 'COMPLETED') RETURNING id INTO v_itemless_order;

    -- Completed totals for the test day are 40 and 30. The first order has
    -- two lines of equal value to exercise the item ID tie-breaker.
    INSERT INTO public.sale_order_item (sale_order_id, product_id, quantity)
    VALUES (v_start_order, v_main, 2), (v_start_order, v_other, 1),
        (v_late_order, v_main, 3), (v_packing_order, v_main, 1),
        (v_cancelled_order, v_main, 5), (v_before_order, v_other, 1),
        (v_after_order, v_other, 1);

    v_default := public.get_sale_order_summary();
    v_day_result := public.get_sale_order_summary(v_day, v_day);
    v_category_result := public.get_sale_order_summary(p_product_category => v_category);

    FOR v_test IN
        SELECT * FROM (VALUES
            ('default returns one row per joined item', jsonb_array_length(v_default->'rows') =
                (SELECT COUNT(*) FROM public.sale_order_item AS i JOIN public.sale_order AS o
                    ON o.id = i.sale_order_id JOIN public.member AS m ON m.id = o.member_id
                    JOIN public.product AS p ON p.id = i.product_id)),
            ('explicit NULL filters match default', public.get_sale_order_summary(NULL, NULL, NULL, NULL, NULL) = v_default),
            ('NULL sorting matches default', public.get_sale_order_summary(NULL, NULL, NULL, NULL, NULL, NULL) = v_default),
            ('default sorting is latest first', NOT EXISTS (
                SELECT 1 FROM jsonb_array_elements(v_default->'rows') WITH ORDINALITY AS a(row_data, pos)
                JOIN jsonb_array_elements(v_default->'rows') WITH ORDINALITY AS b(row_data, pos)
                    ON b.pos = a.pos + 1
                WHERE (a.row_data->>'order_date')::TIMESTAMP < (b.row_data->>'order_date')::TIMESTAMP)),
            ('all detail fields and line amount', EXISTS (
                SELECT 1 FROM jsonb_array_elements(v_day_result->'rows') AS r(row_data)
                WHERE r.row_data = jsonb_build_object('order_id', v_start_order, 'order_date', v_day::TIMESTAMP,
                    'customer_name', 'summary_a_' || v_suffix, 'gender', 'M', 'product_name', 'Summary Test Main',
                    'product_category', v_category, 'quantity', 2, 'unit_price', 10, 'total_amount', 20,
                    'status', 'COMPLETED'))),
            ('itemless order excluded', NOT EXISTS (
                SELECT 1 FROM jsonb_array_elements(v_default->'rows') AS r(row_data)
                WHERE (r.row_data->>'order_id')::INTEGER = v_itemless_order)),
            ('start only includes midnight and after-end order', public.get_sale_order_summary(v_day)->'rows'
                @> jsonb_build_array(jsonb_build_object('order_id', v_start_order), jsonb_build_object('order_id', v_after_order))),
            ('start only excludes earlier orders', NOT EXISTS (
                SELECT 1 FROM jsonb_array_elements(public.get_sale_order_summary(v_day)->'rows') AS r(row_data)
                WHERE (r.row_data->>'order_date')::TIMESTAMP < v_day)),
            ('end only includes late end-date order', public.get_sale_order_summary(p_end_date => v_day)->'rows'
                @> jsonb_build_array(jsonb_build_object('order_id', v_late_order), jsonb_build_object('order_id', v_before_order))),
            ('end only excludes midnight after end date', NOT EXISTS (
                SELECT 1 FROM jsonb_array_elements(public.get_sale_order_summary(p_end_date => v_day)->'rows') AS r(row_data)
                WHERE (r.row_data->>'order_date')::TIMESTAMP >= v_day + 1)),
            ('identical start and end dates include exactly five lines', jsonb_array_length(v_day_result->'rows') = 5
                AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_day_result->'rows') AS r(row_data)
                    WHERE (r.row_data->>'order_date')::DATE IS DISTINCT FROM v_day)),
            ('two-day range includes both dates and excludes the following midnight',
                public.get_sale_order_summary(v_day - 1, v_day)->'rows'
                    @> jsonb_build_array(jsonb_build_object('order_id', v_before_order),
                        jsonb_build_object('order_id', v_late_order))
                AND jsonb_array_length(public.get_sale_order_summary(v_day - 1, v_day)->'rows') = 6
                AND NOT (public.get_sale_order_summary(v_day - 1, v_day)->'rows'
                    @> jsonb_build_array(jsonb_build_object('order_id', v_after_order)))),
            ('category only returns four matching lines', jsonb_array_length(v_category_result->'rows') = 4
                AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_category_result->'rows') AS r(row_data)
                    WHERE r.row_data->>'product_category' IS DISTINCT FROM v_category)),
            ('summary returns four exact statistics for the test day', v_day_result->'summary' = jsonb_build_object(
                'total_orders', 4, 'total_customers', 2, 'total_revenue', 70, 'average_order_value', 35)),
            ('category summary uses only matching amounts', v_category_result->'summary' = jsonb_build_object(
                'total_orders', 4, 'total_customers', 2, 'total_revenue', 50, 'average_order_value', 25)),
            ('valid empty search returns zero statistics and empty rows',
                public.get_sale_order_summary(p_product_category => v_category || '_empty') =
                '{"rows":[],"summary":{"total_orders":0,"total_customers":0,"total_revenue":0,"average_order_value":0}}'::JSONB)
        ) AS tests(name, passed)
    LOOP
        IF v_test.passed THEN
            RAISE NOTICE 'PASS: %', v_test.name;
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: %', v_test.name;
            v_failed := v_failed + 1;
        END IF;
    END LOOP;

    -- Check each gender/status in isolation against all returned rows.
    FOR v_test IN
        SELECT * FROM (VALUES ('gender', 'M'), ('gender', 'F'), ('status', 'COMPLETED'),
            ('status', 'PACKING'), ('status', 'CANCELLED')) AS tests(field, expected)
    LOOP
        IF v_test.field = 'gender' THEN
            v_result := public.get_sale_order_summary(p_gender => v_test.expected);
        ELSE
            v_result := public.get_sale_order_summary(p_order_status => v_test.expected);
        END IF;
        IF jsonb_array_length(v_result->'rows') > 0 AND NOT EXISTS (
            SELECT 1 FROM jsonb_array_elements(v_result->'rows') AS r(row_data)
            WHERE r.row_data->>v_test.field IS DISTINCT FROM v_test.expected
        ) AND (v_test.expected NOT IN ('PACKING', 'CANCELLED') OR
            (v_result->'summary' @> '{"total_revenue":0,"average_order_value":0}'::JSONB)) THEN
            RAISE NOTICE 'PASS: independent % filter % and applicable monetary totals', v_test.field, v_test.expected;
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: independent % filter % or applicable monetary totals', v_test.field, v_test.expected;
            v_failed := v_failed + 1;
        END IF;
    END LOOP;

    FOR v_test IN
        SELECT * FROM (VALUES
            ('order_date', ARRAY[v_late_order, v_packing_order, v_cancelled_order, v_start_order, v_start_order]),
            ('total_amount', ARRAY[v_cancelled_order, v_late_order, v_start_order, v_start_order, v_packing_order]),
            ('customer_name', ARRAY[v_start_order, v_start_order, v_late_order, v_packing_order, v_cancelled_order]),
            ('status', ARRAY[v_cancelled_order, v_start_order, v_start_order, v_late_order, v_packing_order])
        ) AS tests(sort_by, expected)
    LOOP
        v_result := public.get_sale_order_summary(v_day, v_day, p_sort_by => v_test.sort_by);
        SELECT jsonb_agg((r.row_data->>'order_id')::INTEGER ORDER BY r.pos) INTO v_actual
        FROM jsonb_array_elements(v_result->'rows') WITH ORDINALITY AS r(row_data, pos);
        IF v_actual = to_jsonb(v_test.expected) AND (
            SELECT array_agg(r.row_data->>'product_name' ORDER BY r.pos)
            FROM jsonb_array_elements(v_result->'rows') WITH ORDINALITY AS r(row_data, pos)
            WHERE (r.row_data->>'order_id')::INTEGER = v_start_order
        ) = ARRAY['Summary Test Main', 'Summary Test Other'] THEN
            RAISE NOTICE 'PASS: % preserves expected JSON order and ID tie-breakers', v_test.sort_by;
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: sort %, expected order IDs %, got %', v_test.sort_by, v_test.expected, v_actual;
            v_failed := v_failed + 1;
        END IF;
    END LOOP;

    v_result := public.get_sale_order_summary(v_day - 1, v_day, v_category, 'M', 'COMPLETED', 'total_amount');
    IF jsonb_array_length(v_result->'rows') = 2
        AND (v_result->'rows'->0->>'order_id')::INTEGER = v_late_order
        AND (v_result->'rows'->1->>'order_id')::INTEGER = v_start_order
        AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_result->'rows') AS r(row_data)
            WHERE (r.row_data->>'order_date')::DATE NOT BETWEEN v_day - 1 AND v_day
                OR r.row_data->>'product_category' IS DISTINCT FROM v_category
                OR r.row_data->>'gender' IS DISTINCT FROM 'M'
                OR r.row_data->>'status' IS DISTINCT FROM 'COMPLETED')
        AND v_result->'summary' = '{"total_orders":2,"total_customers":1,"total_revenue":50,"average_order_value":25}'::JSONB THEN
        RAISE NOTICE 'PASS: combined filtering, sorting, and filtered summary';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: combined filtering, sorting, or filtered summary';
        v_failed := v_failed + 1;
    END IF;

    FOR v_test IN
        SELECT * FROM (VALUES
            ('reversed dates', v_day + 1, v_day, NULL, NULL, NULL, NULL, 'Start date must not be later than end date.'),
            ('invalid category', NULL, NULL, v_category || '_invalid', NULL, NULL, NULL, 'Please select a valid product category.'),
            ('invalid gender', NULL, NULL, NULL, 'X', NULL, NULL, 'Please select a valid gender.'),
            ('invalid status', NULL, NULL, NULL, NULL, 'INVALID', NULL, 'Please select a valid order status.'),
            ('invalid sort', NULL, NULL, NULL, NULL, NULL, 'INVALID', 'Please select a valid sort option.'),
            ('empty category', NULL, NULL, '', NULL, NULL, NULL, 'Please select a valid product category.'),
            ('empty gender', NULL, NULL, NULL, '', NULL, NULL, 'Please select a valid gender.'),
            ('empty status', NULL, NULL, NULL, NULL, '', NULL, 'Please select a valid order status.'),
            ('empty sort', NULL, NULL, NULL, NULL, NULL, '', 'Please select a valid sort option.')
        ) AS tests(name, start_date, end_date, category, gender, status, sort_by, expected_message)
    LOOP
        BEGIN
            PERFORM public.get_sale_order_summary(v_test.start_date, v_test.end_date,
                v_test.category, v_test.gender, v_test.status, v_test.sort_by);
            RAISE EXCEPTION 'Unexpectedly accepted %', v_test.name USING ERRCODE = 'P0002';
        EXCEPTION WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_message = MESSAGE_TEXT;
            IF v_state = 'P0001' AND v_message = v_test.expected_message THEN
                RAISE NOTICE 'PASS: % rejected with exact SQLSTATE and message', v_test.name;
                v_passed := v_passed + 1;
            ELSE
                RAISE NOTICE 'FAIL: %: expected [P0001] "%", got [%] "%"',
                    v_test.name, v_test.expected_message, v_state, v_message;
                v_failed := v_failed + 1;
            END IF;
        END;
    END LOOP;

    RAISE NOTICE 'GET_SALE_ORDER_SUMMARY TEST SUMMARY: % passed, % failed', v_passed, v_failed;
END;
$$ LANGUAGE PLPGSQL;

ROLLBACK;
