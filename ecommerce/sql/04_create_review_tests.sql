-- ============================================
-- CREATE_REVIEW FUNCTION TESTS
-- ============================================
-- All test rows are rolled back at the end. SERIAL
-- sequence numbers consumed by inserts are not rolled back by PostgreSQL.

BEGIN;

DO $$
DECLARE
    v_review_id INTEGER;
    v_second_review_id INTEGER;
    v_order_id INTEGER;
    v_bad_member INTEGER;
    v_bad_product INTEGER;
    v_before_count BIGINT;
    v_after_count BIGINT;
    v_purchase_count BIGINT;
    v_test RECORD;
    v_expected_state TEXT;
    v_error_state TEXT;
    v_error_message TEXT;
    v_passed INTEGER := 0;
    v_failed INTEGER := 0;
BEGIN
    -- Seed data: member 2 bought product 1 in completed order 1;
    -- member 3 bought product 2 in completed order 2. Member 4 bought
    -- product 4 only in packing order 16. Member 2 did not buy product 20.
    -- Avoid altering any review that was already present before this test.
    IF EXISTS (SELECT 1 FROM public.review WHERE member_id = 2 AND product_id = 1)
        OR EXISTS (SELECT 1 FROM public.review WHERE member_id = 3 AND product_id = 2)
        OR EXISTS (SELECT 1 FROM public.review WHERE member_id = 4 AND product_id = 3) THEN
        RAISE EXCEPTION 'Test review pairs (2,1), (3,2), and (4,3) must be unused';
    END IF;

    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_member FROM public.member;
    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_product FROM public.product;

    -- Add a second completed purchase of the same product, without touching
    -- the existing order. The function must still create only one review.
    INSERT INTO public.sale_order (member_id, order_datetime, status)
    VALUES (2, now(), 'COMPLETED') RETURNING id INTO v_order_id;
    INSERT INTO public.sale_order_item (sale_order_id, product_id, quantity)
    VALUES (v_order_id, 1, 1);

    SELECT COUNT(*) INTO v_purchase_count
    FROM public.sale_order AS so
    JOIN public.sale_order_item AS soi ON soi.sale_order_id = so.id
    WHERE so.member_id = 2 AND soi.product_id = 1 AND so.status = 'COMPLETED';
    IF v_purchase_count >= 2 THEN
        RAISE NOTICE 'PASS: multiple completed purchases fixture (% orders)', v_purchase_count;
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: multiple completed purchases fixture missing';
        v_failed := v_failed + 1;
    END IF;

    BEGIN
        SELECT public.create_review(2, 1, 5, 'Excellent bottle') INTO v_review_id;
        IF v_review_id IS NOT NULL THEN
            RAISE NOTICE 'PASS: successful review creation after completed purchase';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: create_review returned NULL';
            v_failed := v_failed + 1;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: successful review creation: %', SQLERRM;
        v_failed := v_failed + 1;
    END;

    IF v_review_id IS NOT NULL THEN
        IF EXISTS (SELECT 1 FROM public.review WHERE id = v_review_id
            AND member_id = 2 AND product_id = 1) THEN
            RAISE NOTICE 'PASS: returned ID identifies the inserted review';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: returned review ID does not match stored row';
            v_failed := v_failed + 1;
        END IF;

        IF EXISTS (SELECT 1 FROM public.review WHERE id = v_review_id
            AND rating = 5 AND review_text = 'Excellent bottle'
            AND created_at = now()::TIMESTAMP
            AND updated_at = now()::TIMESTAMP) THEN
            RAISE NOTICE 'PASS: stored details and default timestamps';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: stored review details or timestamps';
            v_failed := v_failed + 1;
        END IF;

        IF v_purchase_count >= 2 AND EXISTS (
            SELECT 1 FROM public.review WHERE id = v_review_id
                AND member_id = 2 AND product_id = 1
        ) THEN
            RAISE NOTICE 'PASS: review creation with multiple completed purchases';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: multiple-purchase review creation';
            v_failed := v_failed + 1;
        END IF;

        IF EXISTS (SELECT 1 FROM public.review WHERE id = v_review_id AND rating = 5) THEN
            RAISE NOTICE 'PASS: maximum valid rating (5)';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: maximum valid rating (5)';
            v_failed := v_failed + 1;
        END IF;
    END IF;

    BEGIN
        SELECT public.create_review(3, 2, 1, 'Good product') INTO v_second_review_id;
        IF EXISTS (SELECT 1 FROM public.review WHERE id = v_second_review_id
            AND member_id = 3 AND product_id = 2 AND rating = 1) THEN
            RAISE NOTICE 'PASS: minimum valid rating (1)';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: minimum valid rating (1)';
            v_failed := v_failed + 1;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: minimum valid rating (1): %', SQLERRM;
        v_failed := v_failed + 1;
    END;

    -- Expected errors are checked by SQLSTATE and exact message. A nested
    -- exception block rolls back an unexpectedly accepted review too.
    FOR v_test IN
        SELECT * FROM (VALUES
            ('invalid member ID', v_bad_member, 1, 3::NUMERIC, 'Test'::TEXT,
                'Your account could not be found. Please log in again.'),
            ('NULL member ID', NULL::INTEGER, 1, 3::NUMERIC, 'Test'::TEXT,
                'Your account could not be found. Please log in again.'),
            ('invalid product ID', 2, v_bad_product, 3::NUMERIC, 'Test'::TEXT,
                'The selected product does not exist.'),
            ('NULL product ID', 2, NULL::INTEGER, 3::NUMERIC, 'Test'::TEXT,
                'Please select a product.'),
            ('product not purchased', 2, 20, 3::NUMERIC, 'Test'::TEXT,
                'You can only review products you have purchased in a completed order.'),
            ('packing order only', 4, 4, 3::NUMERIC, 'Test'::TEXT,
                'You can only review products you have purchased in a completed order.'),
            ('duplicate review', 2, 1, 3::NUMERIC, 'Duplicate'::TEXT,
                'You have already reviewed this product.'),
            ('rating below 1', 4, 3, 0::NUMERIC, 'Test'::TEXT,
                'Please select a rating between 1 and 5 stars.'),
            ('rating above 5', 4, 3, 6::NUMERIC, 'Test'::TEXT,
                'Please select a rating between 1 and 5 stars.'),
            ('fractional rating', 4, 3, 2.5::NUMERIC, 'Test'::TEXT,
                'Please select a rating between 1 and 5 stars.'),
            ('NULL rating', 4, 3, NULL::NUMERIC, 'Test'::TEXT,
                'Please select a rating.'),
            ('NULL review text', 4, 3, 3::NUMERIC, NULL::TEXT,
                'Please enter your review.'),
            ('empty review text', 4, 3, 3::NUMERIC, ''::TEXT,
                'Please enter your review.'),
            ('space-only review text', 4, 3, 3::NUMERIC, '   '::TEXT,
                'Please enter your review.'),
            ('tab-only review text', 4, 3, 3::NUMERIC, chr(9)::TEXT,
                'Please enter your review.'),
            ('newline-only review text', 4, 3, 3::NUMERIC, chr(10)::TEXT,
                'Please enter your review.'),
            ('mixed whitespace review text', 4, 3, 3::NUMERIC,
                (chr(9) || ' ' || chr(10))::TEXT, 'Please enter your review.')
        ) AS tests(name, member_id, product_id, rating, review_text, expected_message)
    LOOP
        v_expected_state := CASE WHEN v_test.name = 'duplicate review' THEN 'RV001' ELSE 'P0001' END;
        SELECT COUNT(*) INTO v_before_count FROM public.review;
        BEGIN
            PERFORM public.create_review(v_test.member_id, v_test.product_id,
                v_test.rating, v_test.review_text);
            -- Raise inside this block so an unexpected insertion is rolled back.
            RAISE EXCEPTION 'create_review unexpectedly accepted %', v_test.name
                USING ERRCODE = 'P0002';
        EXCEPTION WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS v_error_state = RETURNED_SQLSTATE,
                v_error_message = MESSAGE_TEXT;
            IF v_error_state = v_expected_state AND v_error_message = v_test.expected_message THEN
                RAISE NOTICE 'PASS: % rejected with expected message', v_test.name;
                v_passed := v_passed + 1;
            ELSE
                RAISE NOTICE 'FAIL: %: expected [%] "%", got [%] "%"', v_test.name,
                    v_expected_state, v_test.expected_message, v_error_state, v_error_message;
                v_failed := v_failed + 1;
            END IF;
        END;
        SELECT COUNT(*) INTO v_after_count FROM public.review;
        IF v_after_count = v_before_count THEN
            RAISE NOTICE 'PASS: % created no review record', v_test.name;
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: % changed review count from % to %', v_test.name,
                v_before_count, v_after_count;
            v_failed := v_failed + 1;
        END IF;
    END LOOP;

    RAISE NOTICE 'CREATE_REVIEW TEST SUMMARY: % passed, % failed', v_passed, v_failed;
END;
$$ LANGUAGE PLPGSQL;

ROLLBACK;
