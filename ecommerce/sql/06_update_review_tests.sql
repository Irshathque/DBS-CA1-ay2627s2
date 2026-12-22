-- ============================================
-- UPDATE_REVIEW FUNCTION TESTS
-- ============================================
-- All fixture rows are rolled back. SERIAL sequence values are not rolled back.

BEGIN;

DO $$
DECLARE
    v_suffix TEXT := txid_current()::TEXT;
    v_member_id INTEGER;
    v_other_member_id INTEGER;
    v_product_id INTEGER;
    v_other_product_id INTEGER;
    v_review_id INTEGER;
    v_other_review_id INTEGER;
    v_parent_id INTEGER;
    v_reply_id INTEGER;
    v_nested_id INTEGER;
    v_returned_id INTEGER;
    v_bad_member INTEGER;
    v_bad_review INTEGER;
    v_comment_count INTEGER;
    v_before_time TIMESTAMP WITHOUT TIME ZONE;
    v_after_time TIMESTAMP WITHOUT TIME ZONE;
    v_original public.review%ROWTYPE;
    v_other_original public.review%ROWTYPE;
    v_before public.review%ROWTYPE;
    v_after public.review%ROWTYPE;
    v_test RECORD;
    v_error_state TEXT;
    v_error_message TEXT;
    v_passed INTEGER := 0;
    v_failed INTEGER := 0;
BEGIN
    -- Separate transaction-only members and products avoid customer/Postman pairs.
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('ur_owner_' || v_suffix, 'ur_owner_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'M')
    RETURNING id INTO v_member_id;
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('ur_other_' || v_suffix, 'ur_other_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'F')
    RETURNING id INTO v_other_member_id;

    INSERT INTO public.product (name, unit_price)
    VALUES ('Update Review Test Product', 10.00) RETURNING id INTO v_product_id;
    INSERT INTO public.product (name, unit_price)
    VALUES ('Unrelated Update Test Product', 20.00) RETURNING id INTO v_other_product_id;

    INSERT INTO public.review (member_id, product_id, rating, review_text, created_at, updated_at)
    VALUES (v_member_id, v_product_id, 2, 'Original review',
        TIMESTAMP '2024-01-01 09:00:00', TIMESTAMP '2024-01-02 10:00:00')
    RETURNING id INTO v_review_id;
    INSERT INTO public.review (member_id, product_id, rating, review_text, created_at, updated_at)
    VALUES (v_other_member_id, v_other_product_id, 4, 'Unrelated review',
        TIMESTAMP '2024-02-01 09:00:00', TIMESTAMP '2024-02-02 10:00:00')
    RETURNING id INTO v_other_review_id;

    INSERT INTO public.comment (review_id, member_id, comment_text, created_at)
    VALUES (v_review_id, v_other_member_id, 'Parent comment',
        TIMESTAMP '2024-03-01 09:00:00') RETURNING id INTO v_parent_id;
    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text, created_at)
    VALUES (v_review_id, v_member_id, v_parent_id, 'Reply comment',
        TIMESTAMP '2024-03-02 09:00:00') RETURNING id INTO v_reply_id;
    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text, created_at)
    VALUES (v_review_id, v_other_member_id, v_reply_id, 'Nested reply',
        TIMESTAMP '2024-03-03 09:00:00') RETURNING id INTO v_nested_id;

    SELECT * INTO v_original FROM public.review WHERE id = v_review_id;
    SELECT * INTO v_other_original FROM public.review WHERE id = v_other_review_id;

    -- clock_timestamp() is checked within a time window around the call.
    v_before_time := clock_timestamp()::TIMESTAMP;
    BEGIN
        SELECT public.update_review(v_member_id, v_review_id, 3, 'Updated review')
        INTO v_returned_id;
        RAISE NOTICE 'PASS: owner successfully updated the review';
        v_passed := v_passed + 1;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: owner update: %', SQLERRM;
        v_failed := v_failed + 1;
    END;
    v_after_time := clock_timestamp()::TIMESTAMP;
    SELECT * INTO v_after FROM public.review WHERE id = v_review_id;

    IF v_returned_id = v_review_id THEN
        RAISE NOTICE 'PASS: returned updated review ID';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: returned review ID';
        v_failed := v_failed + 1;
    END IF;

    IF v_after.rating = 3 AND v_after.review_text = 'Updated review' THEN
        RAISE NOTICE 'PASS: rating and review text updated';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: updated rating or text';
        v_failed := v_failed + 1;
    END IF;

    IF v_after.updated_at > v_original.updated_at
        AND v_after.updated_at BETWEEN v_before_time AND v_after_time THEN
        RAISE NOTICE 'PASS: updated_at refreshed at write time';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: updated_at was not refreshed within the write window';
        v_failed := v_failed + 1;
    END IF;

    IF v_after.created_at IS NOT DISTINCT FROM v_original.created_at THEN
        RAISE NOTICE 'PASS: created_at unchanged';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: created_at changed';
        v_failed := v_failed + 1;
    END IF;

    IF v_after.member_id = v_original.member_id
        AND v_after.product_id = v_original.product_id THEN
        RAISE NOTICE 'PASS: member_id and product_id unchanged';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: member_id or product_id changed';
        v_failed := v_failed + 1;
    END IF;

    BEGIN
        SELECT public.update_review(v_member_id, v_review_id, 1, 'Minimum rating')
        INTO v_returned_id;
        IF v_returned_id = v_review_id AND EXISTS (
            SELECT 1 FROM public.review WHERE id = v_review_id
                AND rating = 1 AND review_text = 'Minimum rating'
        ) THEN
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

    BEGIN
        SELECT public.update_review(v_member_id, v_review_id, 5, 'Maximum rating')
        INTO v_returned_id;
        IF v_returned_id = v_review_id AND EXISTS (
            SELECT 1 FROM public.review WHERE id = v_review_id
                AND rating = 5 AND review_text = 'Maximum rating'
        ) THEN
            RAISE NOTICE 'PASS: maximum valid rating (5)';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: maximum valid rating (5)';
            v_failed := v_failed + 1;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: maximum valid rating (5): %', SQLERRM;
        v_failed := v_failed + 1;
    END;

    SELECT COUNT(*) INTO v_comment_count FROM public.comment WHERE review_id = v_review_id;
    IF v_comment_count = 3
        AND EXISTS (SELECT 1 FROM public.comment WHERE id = v_parent_id
            AND review_id = v_review_id AND member_id = v_other_member_id
            AND parent_comment_id IS NULL AND comment_text = 'Parent comment'
            AND created_at = TIMESTAMP '2024-03-01 09:00:00'
            AND is_deleted = FALSE AND deleted_at IS NULL)
        AND EXISTS (SELECT 1 FROM public.comment WHERE id = v_reply_id
            AND review_id = v_review_id AND member_id = v_member_id
            AND parent_comment_id = v_parent_id AND comment_text = 'Reply comment'
            AND created_at = TIMESTAMP '2024-03-02 09:00:00'
            AND is_deleted = FALSE AND deleted_at IS NULL)
        AND EXISTS (SELECT 1 FROM public.comment WHERE id = v_nested_id
            AND review_id = v_review_id AND member_id = v_other_member_id
            AND parent_comment_id = v_reply_id AND comment_text = 'Nested reply'
            AND created_at = TIMESTAMP '2024-03-03 09:00:00'
            AND is_deleted = FALSE AND deleted_at IS NULL) THEN
        RAISE NOTICE 'PASS: comments and nested replies unchanged';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: comments or nested replies changed';
        v_failed := v_failed + 1;
    END IF;

    SELECT * INTO v_after FROM public.review WHERE id = v_other_review_id;
    IF v_after IS NOT DISTINCT FROM v_other_original THEN
        RAISE NOTICE 'PASS: unrelated review unchanged';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: unrelated review changed';
        v_failed := v_failed + 1;
    END IF;

    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_member FROM public.member;
    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_review FROM public.review;

    -- Each expected exception runs in its own subtransaction. Compare the
    -- complete review row before and after, including updated_at.
    FOR v_test IN
        SELECT * FROM (VALUES
            ('invalid member ID', v_bad_member, v_review_id, 3::NUMERIC, 'Valid text'::TEXT,
                'Your account could not be found. Please log in again.'),
            ('NULL member ID', NULL::INTEGER, v_review_id, 3::NUMERIC, 'Valid text'::TEXT,
                'Your account could not be found. Please log in again.'),
            ('invalid review ID', v_member_id, v_bad_review, 3::NUMERIC, 'Valid text'::TEXT,
                'The selected review does not exist.'),
            ('NULL review ID', v_member_id, NULL::INTEGER, 3::NUMERIC, 'Valid text'::TEXT,
                'Please select a review to update.'),
            ('another member review', v_other_member_id, v_review_id, 3::NUMERIC, 'Valid text'::TEXT,
                'You can only update your own reviews.'),
            ('rating below 1', v_member_id, v_review_id, 0::NUMERIC, 'Valid text'::TEXT,
                'Please select a rating between 1 and 5 stars.'),
            ('rating above 5', v_member_id, v_review_id, 6::NUMERIC, 'Valid text'::TEXT,
                'Please select a rating between 1 and 5 stars.'),
            ('fractional rating', v_member_id, v_review_id, 2.5::NUMERIC, 'Valid text'::TEXT,
                'Please select a rating between 1 and 5 stars.'),
            ('NULL rating', v_member_id, v_review_id, NULL::NUMERIC, 'Valid text'::TEXT,
                'Please select a rating.'),
            ('NULL review text', v_member_id, v_review_id, 3::NUMERIC, NULL::TEXT,
                'Please enter your review.'),
            ('empty review text', v_member_id, v_review_id, 3::NUMERIC, ''::TEXT,
                'Please enter your review.'),
            ('space-only review text', v_member_id, v_review_id, 3::NUMERIC, '   '::TEXT,
                'Please enter your review.'),
            ('tab-only review text', v_member_id, v_review_id, 3::NUMERIC, chr(9)::TEXT,
                'Please enter your review.'),
            ('newline-only review text', v_member_id, v_review_id, 3::NUMERIC, chr(10)::TEXT,
                'Please enter your review.'),
            ('mixed whitespace review text', v_member_id, v_review_id, 3::NUMERIC,
                (chr(9) || ' ' || chr(10))::TEXT, 'Please enter your review.')
        ) AS tests(name, member_id, review_id, rating, review_text, expected_message)
    LOOP
        SELECT * INTO v_before FROM public.review WHERE id = v_review_id;
        BEGIN
            PERFORM public.update_review(v_test.member_id, v_test.review_id,
                v_test.rating, v_test.review_text);
            -- An unexpectedly accepted update is rolled back with this block.
            RAISE EXCEPTION 'update_review unexpectedly accepted %', v_test.name
                USING ERRCODE = 'P0002';
        EXCEPTION WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS v_error_state = RETURNED_SQLSTATE,
                v_error_message = MESSAGE_TEXT;
            IF v_error_state = 'P0001' AND v_error_message = v_test.expected_message THEN
                RAISE NOTICE 'PASS: % rejected with expected SQLSTATE and message', v_test.name;
                v_passed := v_passed + 1;
            ELSE
                RAISE NOTICE 'FAIL: %: expected [P0001] "%", got [%] "%"', v_test.name,
                    v_test.expected_message, v_error_state, v_error_message;
                v_failed := v_failed + 1;
            END IF;
        END;
        SELECT * INTO v_after FROM public.review WHERE id = v_review_id;
        IF v_before IS NOT DISTINCT FROM v_after THEN
            RAISE NOTICE 'PASS: % left every review field unchanged', v_test.name;
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: % changed review data or updated_at', v_test.name;
            v_failed := v_failed + 1;
        END IF;
    END LOOP;

    RAISE NOTICE 'UPDATE_REVIEW TEST SUMMARY: % passed, % failed', v_passed, v_failed;
END;
$$ LANGUAGE PLPGSQL;

ROLLBACK;
