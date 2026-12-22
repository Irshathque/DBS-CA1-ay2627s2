-- ============================================
-- GET_REVIEWS FUNCTION TESTS
-- ============================================
-- All fixtures are created inside this transaction and rolled back.
-- SERIAL sequence numbers consumed by inserts are not rolled back.

BEGIN;

DO $$
DECLARE
    v_suffix TEXT := txid_current()::TEXT;
    v_member_id INTEGER;
    v_other_member_id INTEGER;
    v_empty_member_id INTEGER;
    v_product_one INTEGER;
    v_product_two INTEGER;
    v_product_three INTEGER;
    v_review_one INTEGER;
    v_review_two INTEGER;
    v_review_three INTEGER;
    v_other_review INTEGER;
    v_bad_member INTEGER;
    v_count INTEGER := 0;
    v_ids INTEGER[] := ARRAY[]::INTEGER[];
    v_previous_updated_at TIMESTAMP WITHOUT TIME ZONE;
    v_previous_id INTEGER;
    v_updated_order_ok BOOLEAN := TRUE;
    v_tie_order_ok BOOLEAN := TRUE;
    v_members_ok BOOLEAN := TRUE;
    v_row RECORD;
    v_test RECORD;
    v_error_state TEXT;
    v_error_message TEXT;
    v_passed INTEGER := 0;
    v_failed INTEGER := 0;
BEGIN
    -- New members and products avoid existing customer and Postman reviews.
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('gr_member_' || v_suffix, 'gr_member_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'M')
    RETURNING id INTO v_member_id;
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('gr_other_' || v_suffix, 'gr_other_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'F')
    RETURNING id INTO v_other_member_id;
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('gr_empty_' || v_suffix, 'gr_empty_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'M')
    RETURNING id INTO v_empty_member_id;

    INSERT INTO public.product (name, unit_price)
    VALUES ('Get Reviews Test Product A', 10.00) RETURNING id INTO v_product_one;
    INSERT INTO public.product (name, unit_price)
    VALUES ('Get Reviews Test Product B', 20.00) RETURNING id INTO v_product_two;
    INSERT INTO public.product (name, unit_price)
    VALUES ('Get Reviews Test Product C', 30.00) RETURNING id INTO v_product_three;

    -- Two reviews share the newest update time to test the ID tie-breaker.
    INSERT INTO public.review (member_id, product_id, rating, review_text, created_at, updated_at)
    VALUES (v_member_id, v_product_one, 1, 'Review A',
        TIMESTAMP '2024-01-01 09:00:00', TIMESTAMP '2024-01-02 10:00:00')
    RETURNING id INTO v_review_one;
    INSERT INTO public.review (member_id, product_id, rating, review_text, created_at, updated_at)
    VALUES (v_member_id, v_product_two, 3, 'Review B',
        TIMESTAMP '2024-02-01 09:00:00', TIMESTAMP '2024-02-03 10:00:00')
    RETURNING id INTO v_review_two;
    INSERT INTO public.review (member_id, product_id, rating, review_text, created_at, updated_at)
    VALUES (v_member_id, v_product_three, 5, 'Review C',
        TIMESTAMP '2024-02-02 09:00:00', TIMESTAMP '2024-02-03 10:00:00')
    RETURNING id INTO v_review_three;
    INSERT INTO public.review (member_id, product_id, rating, review_text, created_at, updated_at)
    VALUES (v_other_member_id, v_product_one, 4, 'Other member review',
        TIMESTAMP '2024-03-01 09:00:00', TIMESTAMP '2024-03-02 10:00:00')
    RETURNING id INTO v_other_review;

    FOR v_row IN SELECT * FROM public.get_reviews(v_member_id) LOOP
        v_count := v_count + 1;
        v_ids := array_append(v_ids, v_row.review_id);
        IF v_row.member_id IS DISTINCT FROM v_member_id THEN
            v_members_ok := FALSE;
        END IF;
        IF v_previous_updated_at IS NOT NULL THEN
            IF v_row.updated_at > v_previous_updated_at THEN
                v_updated_order_ok := FALSE;
            END IF;
            IF v_row.updated_at = v_previous_updated_at
                AND v_row.review_id > v_previous_id THEN
                v_tie_order_ok := FALSE;
            END IF;
        END IF;
        v_previous_updated_at := v_row.updated_at;
        v_previous_id := v_row.review_id;
    END LOOP;

    IF v_count = 3 THEN
        RAISE NOTICE 'PASS: correct number of member reviews (3)';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: expected 3 member reviews, got %', v_count;
        v_failed := v_failed + 1;
    END IF;

    IF v_ids @> ARRAY[v_review_one, v_review_two, v_review_three]
        AND v_count = 3 THEN
        RAISE NOTICE 'PASS: all three member reviews returned';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: missing or unexpected member review IDs';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_reviews(v_member_id) AS gr
        WHERE gr.review_id = v_review_one AND gr.member_id = v_member_id
            AND gr.product_id = v_product_one AND gr.product_name = 'Get Reviews Test Product A'
            AND gr.rating = 1 AND gr.review_text = 'Review A'
            AND gr.created_at = TIMESTAMP '2024-01-01 09:00:00'
            AND gr.updated_at = TIMESTAMP '2024-01-02 10:00:00'
    ) THEN
        RAISE NOTICE 'PASS: first review has all expected stored columns and values';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: first review columns or values differ';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_reviews(v_member_id) AS gr
        WHERE gr.review_id = v_review_two AND gr.member_id = v_member_id
            AND gr.product_id = v_product_two AND gr.product_name = 'Get Reviews Test Product B'
            AND gr.rating = 3 AND gr.review_text = 'Review B'
            AND gr.created_at = TIMESTAMP '2024-02-01 09:00:00'
            AND gr.updated_at = TIMESTAMP '2024-02-03 10:00:00'
    ) THEN
        RAISE NOTICE 'PASS: second review has all expected stored columns and values';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: second review columns or values differ';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_reviews(v_member_id) AS gr
        WHERE gr.review_id = v_review_three AND gr.member_id = v_member_id
            AND gr.product_id = v_product_three AND gr.product_name = 'Get Reviews Test Product C'
            AND gr.rating = 5 AND gr.review_text = 'Review C'
            AND gr.created_at = TIMESTAMP '2024-02-02 09:00:00'
            AND gr.updated_at = TIMESTAMP '2024-02-03 10:00:00'
    ) THEN
        RAISE NOTICE 'PASS: third review has all expected stored columns and values';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: third review columns or values differ';
        v_failed := v_failed + 1;
    END IF;

    IF v_updated_order_ok AND v_ids[3] = v_review_one THEN
        RAISE NOTICE 'PASS: reviews sorted by updated_at descending';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: updated_at descending order';
        v_failed := v_failed + 1;
    END IF;

    IF v_tie_order_ok AND v_ids[1] = GREATEST(v_review_two, v_review_three)
        AND v_ids[2] = LEAST(v_review_two, v_review_three) THEN
        RAISE NOTICE 'PASS: identical timestamps sorted by review ID descending';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: review ID tie-breaker order';
        v_failed := v_failed + 1;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM public.get_reviews(v_empty_member_id)) THEN
        RAISE NOTICE 'PASS: member with no reviews receives an empty result';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: member with no reviews received rows';
        v_failed := v_failed + 1;
    END IF;

    IF v_members_ok AND NOT v_other_review = ANY(v_ids)
        AND EXISTS (SELECT 1 FROM public.get_reviews(v_other_member_id)
            WHERE review_id = v_other_review) THEN
        RAISE NOTICE 'PASS: other member reviews are excluded';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: other member review filtering';
        v_failed := v_failed + 1;
    END IF;

    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_member FROM public.member;
    -- Match the SQLSTATE and exact customer-facing message, as in create_review tests.
    FOR v_test IN
        SELECT * FROM (VALUES
            ('invalid member ID', v_bad_member),
            ('NULL member ID', NULL::INTEGER)
        ) AS tests(name, member_id)
    LOOP
        BEGIN
            PERFORM * FROM public.get_reviews(v_test.member_id);
            RAISE NOTICE 'FAIL: % was accepted', v_test.name;
            v_failed := v_failed + 1;
        EXCEPTION WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS v_error_state = RETURNED_SQLSTATE,
                v_error_message = MESSAGE_TEXT;
            IF v_error_state = 'P0001'
                AND v_error_message = 'Your account could not be found. Please log in again.' THEN
                RAISE NOTICE 'PASS: % rejected with expected SQLSTATE and message', v_test.name;
                v_passed := v_passed + 1;
            ELSE
                RAISE NOTICE 'FAIL: %: expected [P0001] account message, got [%] "%"',
                    v_test.name, v_error_state, v_error_message;
                v_failed := v_failed + 1;
            END IF;
        END;
    END LOOP;

    RAISE NOTICE 'GET_REVIEWS TEST SUMMARY: % passed, % failed', v_passed, v_failed;
END;
$$ LANGUAGE PLPGSQL;

ROLLBACK;
