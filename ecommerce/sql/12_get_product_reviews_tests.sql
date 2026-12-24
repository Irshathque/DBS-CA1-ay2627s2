-- ============================================
-- GET_PRODUCT_REVIEWS FUNCTION TESTS
-- ============================================
-- All fixtures are rolled back. SERIAL sequence values are not rolled back.

BEGIN;

DO $$
DECLARE
    v_suffix TEXT := txid_current()::TEXT;
    v_member_a INTEGER;
    v_member_b INTEGER;
    v_member_c INTEGER;
    v_viewer INTEGER;
    v_product_id INTEGER;
    v_other_product_id INTEGER;
    v_empty_product_id INTEGER;
    v_review_a INTEGER;
    v_review_b INTEGER;
    v_review_c INTEGER;
    v_other_review INTEGER;
    v_bad_member INTEGER;
    v_bad_product INTEGER;
    v_ids INTEGER[] := ARRAY[]::INTEGER[];
    v_count INTEGER := 0;
    v_sorted BOOLEAN := TRUE;
    v_previous_time TIMESTAMP WITHOUT TIME ZONE;
    v_previous_id INTEGER;
    v_snapshot_before JSONB;
    v_snapshot_after JSONB;
    v_row RECORD;
    v_test RECORD;
    v_error_state TEXT;
    v_error_message TEXT;
    v_passed INTEGER := 0;
    v_failed INTEGER := 0;
BEGIN
    -- Transaction-only members and products avoid customer and Postman rows.
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('gpr_a_' || v_suffix, 'gpr_a_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'M')
    RETURNING id INTO v_member_a;
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('gpr_b_' || v_suffix, 'gpr_b_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'F')
    RETURNING id INTO v_member_b;
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('gpr_c_' || v_suffix, 'gpr_c_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'M')
    RETURNING id INTO v_member_c;
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('gpr_viewer_' || v_suffix, 'gpr_viewer_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'F')
    RETURNING id INTO v_viewer;

    INSERT INTO public.product (name, unit_price)
    VALUES ('Product Reviews Test Bottle', 10.00) RETURNING id INTO v_product_id;
    INSERT INTO public.product (name, unit_price)
    VALUES ('Other Product Reviews Test Bottle', 20.00)
    RETURNING id INTO v_other_product_id;
    INSERT INTO public.product (name, unit_price)
    VALUES ('Empty Product Reviews Test Bottle', 30.00)
    RETURNING id INTO v_empty_product_id;

    -- Two newest reviews share updated_at; the larger review ID must come first.
    INSERT INTO public.review (member_id, product_id, rating, review_text,
        created_at, updated_at)
    VALUES (v_member_a, v_product_id, 1, 'First product review',
        TIMESTAMP '2024-01-01 09:00:00', TIMESTAMP '2024-01-02 10:00:00')
    RETURNING id INTO v_review_a;
    INSERT INTO public.review (member_id, product_id, rating, review_text,
        created_at, updated_at)
    VALUES (v_member_b, v_product_id, 4, 'Second product review',
        TIMESTAMP '2024-02-01 09:00:00', TIMESTAMP '2024-03-01 10:00:00')
    RETURNING id INTO v_review_b;
    INSERT INTO public.review (member_id, product_id, rating, review_text,
        created_at, updated_at)
    VALUES (v_member_c, v_product_id, 5, 'Third product review',
        TIMESTAMP '2024-02-02 09:00:00', TIMESTAMP '2024-03-01 10:00:00')
    RETURNING id INTO v_review_c;
    INSERT INTO public.review (member_id, product_id, rating, review_text,
        created_at, updated_at)
    VALUES (v_member_a, v_other_product_id, 3, 'Different product review',
        TIMESTAMP '2024-04-01 09:00:00', TIMESTAMP '2024-04-02 10:00:00')
    RETURNING id INTO v_other_review;

    SELECT jsonb_build_object(
        'members', (SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY m.id), '[]'::JSONB)
            FROM public.member AS m WHERE m.id IN
                (v_member_a, v_member_b, v_member_c, v_viewer)),
        'products', (SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY p.id), '[]'::JSONB)
            FROM public.product AS p WHERE p.id IN
                (v_product_id, v_other_product_id, v_empty_product_id)),
        'reviews', (SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY r.id), '[]'::JSONB)
            FROM public.review AS r WHERE r.id IN
                (v_review_a, v_review_b, v_review_c, v_other_review))
    ) INTO v_snapshot_before;

    FOR v_row IN SELECT * FROM public.get_product_reviews(v_viewer, v_product_id) LOOP
        v_count := v_count + 1;
        v_ids := array_append(v_ids, v_row.review_id);
        IF v_row.product_id <> v_product_id OR
            (v_previous_time IS NOT NULL AND
                (v_row.updated_at > v_previous_time OR
                    (v_row.updated_at = v_previous_time
                        AND v_row.review_id > v_previous_id))) THEN
            v_sorted := FALSE;
        END IF;
        v_previous_time := v_row.updated_at;
        v_previous_id := v_row.review_id;
    END LOOP;

    IF v_count = 3 AND v_ids @> ARRAY[v_review_a, v_review_b, v_review_c] THEN
        RAISE NOTICE 'PASS: all three reviews from different members returned';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: product review count, IDs or authors';
        v_failed := v_failed + 1;
    END IF;

    IF v_sorted AND v_ids = ARRAY[v_review_c, v_review_b, v_review_a] THEN
        RAISE NOTICE 'PASS: updated_at descending and review ID descending order';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: updated_at or review ID ordering';
        v_failed := v_failed + 1;
    END IF;

    IF v_review_c > v_review_b AND v_ids[1] = v_review_c
        AND v_ids[2] = v_review_b THEN
        RAISE NOTICE 'PASS: identical timestamps use review ID descending';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: identical timestamp tie-breaker';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_product_reviews(v_viewer, v_product_id) AS pr
        WHERE pr.review_id = v_review_a AND pr.member_id = v_member_a
            AND pr.username = 'gpr_a_' || v_suffix
            AND pr.product_id = v_product_id
            AND pr.product_name = 'Product Reviews Test Bottle'
            AND pr.rating = 1 AND pr.review_text = 'First product review'
            AND pr.created_at = TIMESTAMP '2024-01-01 09:00:00'
            AND pr.updated_at = TIMESTAMP '2024-01-02 10:00:00'
            AND pr.can_comment = TRUE
    ) THEN
        RAISE NOTICE 'PASS: first review fields, username and product name';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: first review fields or joined names';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_product_reviews(v_viewer, v_product_id) AS pr
        WHERE pr.review_id = v_review_b AND pr.member_id = v_member_b
            AND pr.username = 'gpr_b_' || v_suffix
            AND pr.product_id = v_product_id
            AND pr.product_name = 'Product Reviews Test Bottle'
            AND pr.rating = 4 AND pr.review_text = 'Second product review'
            AND pr.created_at = TIMESTAMP '2024-02-01 09:00:00'
            AND pr.updated_at = TIMESTAMP '2024-03-01 10:00:00'
            AND pr.can_comment = TRUE
    ) THEN
        RAISE NOTICE 'PASS: second member review fields and timestamps';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: second member review fields';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_product_reviews(v_viewer, v_product_id) AS pr
        WHERE pr.review_id = v_review_c AND pr.member_id = v_member_c
            AND pr.username = 'gpr_c_' || v_suffix
            AND pr.product_id = v_product_id
            AND pr.product_name = 'Product Reviews Test Bottle'
            AND pr.rating = 5 AND pr.review_text = 'Third product review'
            AND pr.created_at = TIMESTAMP '2024-02-02 09:00:00'
            AND pr.updated_at = TIMESTAMP '2024-03-01 10:00:00'
            AND pr.can_comment = TRUE
    ) THEN
        RAISE NOTICE 'PASS: third member review fields and timestamps';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: third member review fields';
        v_failed := v_failed + 1;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM public.get_product_reviews(v_viewer, v_product_id) AS pr
        WHERE pr.review_id = v_other_review OR pr.product_id <> v_product_id
    ) AND EXISTS (
        SELECT 1 FROM public.get_product_reviews(v_viewer, v_other_product_id) AS pr
        WHERE pr.review_id = v_other_review
            AND pr.product_name = 'Other Product Reviews Test Bottle'
    ) THEN
        RAISE NOTICE 'PASS: other product review excluded from selected product';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: product filtering';
        v_failed := v_failed + 1;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM public.get_product_reviews(v_viewer, v_empty_product_id)) THEN
        RAISE NOTICE 'PASS: product without reviews returns empty result';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: empty product returned reviews';
        v_failed := v_failed + 1;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM public.sale_order WHERE member_id = v_viewer)
        AND (SELECT COUNT(*) FROM public.get_product_reviews(v_viewer, v_product_id)) = 3 THEN
        RAISE NOTICE 'PASS: requester can read reviews without buying the product';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: no-purchase retrieval';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_product_reviews(v_member_a, v_product_id) AS pr
        WHERE pr.review_id = v_review_a AND pr.can_comment = FALSE
    ) AND (SELECT COUNT(*) FROM public.get_product_reviews(v_member_a, v_product_id)
        WHERE can_comment = TRUE) = 2 THEN
        RAISE NOTICE 'PASS: author A cannot top-level comment on own review';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: author A permission indicators';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_product_reviews(v_member_b, v_product_id) AS pr
        WHERE pr.review_id = v_review_b AND pr.can_comment = FALSE
    ) AND (SELECT COUNT(*) FROM public.get_product_reviews(v_member_b, v_product_id)
        WHERE can_comment = TRUE) = 2 THEN
        RAISE NOTICE 'PASS: author B cannot top-level comment on own review';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: author B permission indicators';
        v_failed := v_failed + 1;
    END IF;

    IF (SELECT COUNT(*) FROM public.get_product_reviews(v_viewer, v_product_id)
        WHERE can_comment = TRUE) = 3 THEN
        RAISE NOTICE 'PASS: unrelated requester can comment on all three reviews';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: unrelated requester permission indicators';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (SELECT 1 FROM public.get_product_reviews(v_member_a, v_product_id)
        WHERE review_id = v_review_b AND can_comment = TRUE)
        AND EXISTS (SELECT 1 FROM public.get_product_reviews(v_member_b, v_product_id)
            WHERE review_id = v_review_a AND can_comment = TRUE) THEN
        RAISE NOTICE 'PASS: can_comment changes with the requesting member';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: can_comment did not change with requester';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_product_reviews(v_viewer, v_product_id) AS pr
        WHERE pg_typeof(pr.review_id) = 'integer'::REGTYPE
            AND pg_typeof(pr.member_id) = 'integer'::REGTYPE
            AND pg_typeof(pr.username) = 'character varying'::REGTYPE
            AND pg_typeof(pr.product_id) = 'integer'::REGTYPE
            AND pg_typeof(pr.product_name) = 'character varying'::REGTYPE
            AND pg_typeof(pr.rating) = 'smallint'::REGTYPE
            AND pg_typeof(pr.review_text) = 'text'::REGTYPE
            AND pg_typeof(pr.created_at) = 'timestamp without time zone'::REGTYPE
            AND pg_typeof(pr.updated_at) = 'timestamp without time zone'::REGTYPE
            AND pg_typeof(pr.can_comment) = 'boolean'::REGTYPE
    ) THEN
        RAISE NOTICE 'PASS: all ten returned column types match the schema';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: returned column types';
        v_failed := v_failed + 1;
    END IF;

    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_member FROM public.member;
    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_product FROM public.product;
    FOR v_test IN
        SELECT * FROM (VALUES
            ('invalid member ID', v_bad_member, v_product_id,
                'Your account could not be found. Please log in again.'),
            ('NULL member ID', NULL::INTEGER, v_product_id,
                'Your account could not be found. Please log in again.'),
            ('nonexistent product ID', v_viewer, v_bad_product,
                'The selected product does not exist.'),
            ('NULL product ID', v_viewer, NULL::INTEGER,
                'Please select a product.')
        ) AS tests(name, member_id, product_id, expected_message)
    LOOP
        BEGIN
            PERFORM * FROM public.get_product_reviews(v_test.member_id, v_test.product_id);
            RAISE EXCEPTION 'get_product_reviews unexpectedly accepted %', v_test.name
                USING ERRCODE = 'P0002';
        EXCEPTION WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS v_error_state = RETURNED_SQLSTATE,
                v_error_message = MESSAGE_TEXT;
            IF v_error_state = 'P0001' AND v_error_message = v_test.expected_message THEN
                RAISE NOTICE 'PASS: % rejected with exact SQLSTATE and message', v_test.name;
                v_passed := v_passed + 1;
            ELSE
                RAISE NOTICE 'FAIL: %: expected [P0001] "%", got [%] "%"',
                    v_test.name, v_test.expected_message, v_error_state, v_error_message;
                v_failed := v_failed + 1;
            END IF;
        END;
    END LOOP;

    SELECT jsonb_build_object(
        'members', (SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY m.id), '[]'::JSONB)
            FROM public.member AS m WHERE m.id IN
                (v_member_a, v_member_b, v_member_c, v_viewer)),
        'products', (SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY p.id), '[]'::JSONB)
            FROM public.product AS p WHERE p.id IN
                (v_product_id, v_other_product_id, v_empty_product_id)),
        'reviews', (SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY r.id), '[]'::JSONB)
            FROM public.review AS r WHERE r.id IN
                (v_review_a, v_review_b, v_review_c, v_other_review))
    ) INTO v_snapshot_after;
    IF v_snapshot_after = v_snapshot_before THEN
        RAISE NOTICE 'PASS: retrieval and rejected calls changed no fixture records';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: retrieval or rejected call changed fixture records';
        v_failed := v_failed + 1;
    END IF;

    RAISE NOTICE 'GET_PRODUCT_REVIEWS TEST SUMMARY: % passed, % failed',
        v_passed, v_failed;
END;
$$ LANGUAGE PLPGSQL;

ROLLBACK;
