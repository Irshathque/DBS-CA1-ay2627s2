-- ============================================
-- DELETE_REVIEW FUNCTION TESTS
-- ============================================
-- All fixtures are rolled back. SERIAL sequence values are not rolled back.

BEGIN;

DO $$
DECLARE
    v_suffix TEXT := txid_current()::TEXT;
    v_member_id INTEGER;
    v_other_member_id INTEGER;
    v_product_id INTEGER;
    v_no_comment_product_id INTEGER;
    v_order_id INTEGER;
    v_review_id INTEGER;
    v_no_comment_review_id INTEGER;
    v_other_review_id INTEGER;
    v_parent_id INTEGER;
    v_reply_id INTEGER;
    v_nested_id INTEGER;
    v_other_parent_id INTEGER;
    v_other_reply_id INTEGER;
    v_returned_id INTEGER;
    v_replacement_id INTEGER;
    v_bad_member INTEGER;
    v_bad_review INTEGER;
    v_reviews_before JSONB;
    v_reviews_after JSONB;
    v_comments_before JSONB;
    v_comments_after JSONB;
    v_other_original public.review%ROWTYPE;
    v_other_after public.review%ROWTYPE;
    v_other_comments_before JSONB;
    v_other_comments_after JSONB;
    v_test RECORD;
    v_error_state TEXT;
    v_error_message TEXT;
    v_passed INTEGER := 0;
    v_failed INTEGER := 0;
BEGIN
    -- Transaction-only members and products avoid customer and Postman records.
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('dr_owner_' || v_suffix, 'dr_owner_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'M')
    RETURNING id INTO v_member_id;
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('dr_other_' || v_suffix, 'dr_other_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'F')
    RETURNING id INTO v_other_member_id;

    INSERT INTO public.product (name, unit_price)
    VALUES ('Delete Review Test Product', 10.00) RETURNING id INTO v_product_id;
    INSERT INTO public.product (name, unit_price)
    VALUES ('Delete Review No Comments Product', 20.00)
    RETURNING id INTO v_no_comment_product_id;

    -- A completed purchase permits creating a replacement after deletion.
    INSERT INTO public.sale_order (member_id, order_datetime, status)
    VALUES (v_member_id, TIMESTAMP '2025-01-01 09:00:00', 'COMPLETED')
    RETURNING id INTO v_order_id;
    INSERT INTO public.sale_order_item (sale_order_id, product_id, quantity)
    VALUES (v_order_id, v_product_id, 1);

    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (v_member_id, v_product_id, 3, 'Review with comments')
    RETURNING id INTO v_review_id;
    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (v_member_id, v_no_comment_product_id, 2, 'Review without comments')
    RETURNING id INTO v_no_comment_review_id;
    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (v_other_member_id, v_product_id, 5, 'Unrelated member review')
    RETURNING id INTO v_other_review_id;

    -- Another member's parent and nested reply must cascade with the review.
    INSERT INTO public.comment (review_id, member_id, comment_text)
    VALUES (v_review_id, v_other_member_id, 'Parent by another member')
    RETURNING id INTO v_parent_id;
    INSERT INTO public.comment (review_id, member_id, parent_comment_id,
        comment_text, is_deleted, deleted_at)
    VALUES (v_review_id, v_member_id, v_parent_id, NULL, TRUE,
        TIMESTAMP '2025-02-01 10:00:00')
    RETURNING id INTO v_reply_id;
    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (v_review_id, v_other_member_id, v_reply_id, 'Nested reply by another member')
    RETURNING id INTO v_nested_id;

    INSERT INTO public.comment (review_id, member_id, comment_text)
    VALUES (v_other_review_id, v_member_id, 'Unrelated parent')
    RETURNING id INTO v_other_parent_id;
    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (v_other_review_id, v_other_member_id, v_other_parent_id, 'Unrelated reply')
    RETURNING id INTO v_other_reply_id;

    SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY r.id), '[]'::JSONB)
    INTO v_reviews_before
    FROM public.review AS r
    WHERE r.id IN (v_review_id, v_no_comment_review_id, v_other_review_id);
    SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
    INTO v_comments_before
    FROM public.comment AS c
    WHERE c.review_id IN (v_review_id, v_no_comment_review_id, v_other_review_id);

    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_member FROM public.member;
    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_review FROM public.review;

    -- Each expected exception has its own subtransaction. A surprise deletion
    -- is rolled back by the deliberately raised P0002 exception.
    FOR v_test IN
        SELECT * FROM (VALUES
            ('invalid member ID', v_bad_member, v_review_id,
                'Your account could not be found. Please log in again.'),
            ('NULL member ID', NULL::INTEGER, v_review_id,
                'Your account could not be found. Please log in again.'),
            ('nonexistent review ID', v_member_id, v_bad_review,
                'The selected review does not exist.'),
            ('NULL review ID', v_member_id, NULL::INTEGER,
                'Please select a review to delete.'),
            ('another member review', v_other_member_id, v_review_id,
                'You can only delete your own reviews.')
        ) AS tests(name, member_id, review_id, expected_message)
    LOOP
        BEGIN
            PERFORM public.delete_review(v_test.member_id, v_test.review_id);
            RAISE EXCEPTION 'delete_review unexpectedly accepted %', v_test.name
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

        SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY r.id), '[]'::JSONB)
        INTO v_reviews_after
        FROM public.review AS r
        WHERE r.id IN (v_review_id, v_no_comment_review_id, v_other_review_id);
        SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
        INTO v_comments_after
        FROM public.comment AS c
        WHERE c.review_id IN (v_review_id, v_no_comment_review_id, v_other_review_id);
        IF v_reviews_after = v_reviews_before AND v_comments_after = v_comments_before THEN
            RAISE NOTICE 'PASS: % left all fixture reviews and comments unchanged', v_test.name;
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: % changed a fixture review or comment', v_test.name;
            v_failed := v_failed + 1;
        END IF;
    END LOOP;

    IF NOT EXISTS (SELECT 1 FROM public.comment WHERE review_id = v_no_comment_review_id) THEN
        RAISE NOTICE 'PASS: no-comment review fixture has no comments';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: no-comment review fixture has comments';
        v_failed := v_failed + 1;
    END IF;

    v_returned_id := NULL;
    BEGIN
        SELECT public.delete_review(v_member_id, v_no_comment_review_id)
        INTO v_returned_id;
        RAISE NOTICE 'PASS: owner deleted review without comments';
        v_passed := v_passed + 1;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: deleting review without comments: %', SQLERRM;
        v_failed := v_failed + 1;
    END;
    IF v_returned_id = v_no_comment_review_id
        AND NOT EXISTS (SELECT 1 FROM public.review WHERE id = v_no_comment_review_id) THEN
        RAISE NOTICE 'PASS: no-comment review returned its ID and was removed';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: no-comment review return ID or deletion';
        v_failed := v_failed + 1;
    END IF;

    SELECT * INTO v_other_original FROM public.review WHERE id = v_other_review_id;
    SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
    INTO v_other_comments_before
    FROM public.comment AS c WHERE c.review_id = v_other_review_id;

    IF (SELECT COUNT(*) FROM public.comment WHERE review_id = v_review_id) = 3
        AND EXISTS (SELECT 1 FROM public.comment WHERE id = v_reply_id
            AND is_deleted = TRUE AND comment_text IS NULL AND deleted_at IS NOT NULL)
        AND EXISTS (SELECT 1 FROM public.comment WHERE id = v_nested_id
            AND parent_comment_id = v_reply_id AND member_id = v_other_member_id) THEN
        RAISE NOTICE 'PASS: target has parent, soft-deleted reply and nested reply';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: target comment fixture is incomplete';
        v_failed := v_failed + 1;
    END IF;

    v_returned_id := NULL;
    BEGIN
        SELECT public.delete_review(v_member_id, v_review_id) INTO v_returned_id;
        RAISE NOTICE 'PASS: owner deleted review containing nested comments';
        v_passed := v_passed + 1;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: deleting review with comments: %', SQLERRM;
        v_failed := v_failed + 1;
    END;

    IF v_returned_id = v_review_id THEN
        RAISE NOTICE 'PASS: returned deleted review ID';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: returned deleted review ID';
        v_failed := v_failed + 1;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.review WHERE id = v_review_id) THEN
        RAISE NOTICE 'PASS: deleted review no longer exists';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: deleted review still exists';
        v_failed := v_failed + 1;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.comment WHERE review_id = v_review_id)
        AND NOT EXISTS (SELECT 1 FROM public.comment
            WHERE id IN (v_parent_id, v_reply_id, v_nested_id)) THEN
        RAISE NOTICE 'PASS: parent, soft-deleted reply and nested reply permanently removed';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: deleted review still has comments or replies';
        v_failed := v_failed + 1;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.comment
        WHERE id IN (v_parent_id, v_nested_id) AND member_id = v_other_member_id) THEN
        RAISE NOTICE 'PASS: other member comments on deleted review removed';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: other member comments on deleted review remain';
        v_failed := v_failed + 1;
    END IF;

    SELECT * INTO v_other_after FROM public.review WHERE id = v_other_review_id;
    SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
    INTO v_other_comments_after
    FROM public.comment AS c WHERE c.review_id = v_other_review_id;
    IF v_other_after IS NOT DISTINCT FROM v_other_original
        AND v_other_comments_after = v_other_comments_before
        AND EXISTS (SELECT 1 FROM public.comment WHERE id = v_other_parent_id)
        AND EXISTS (SELECT 1 FROM public.comment WHERE id = v_other_reply_id
            AND parent_comment_id = v_other_parent_id) THEN
        RAISE NOTICE 'PASS: unrelated review, comments and replies unchanged';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: unrelated review or comments changed';
        v_failed := v_failed + 1;
    END IF;

    -- A second deletion must fail without changing the remaining fixtures.
    BEGIN
        PERFORM public.delete_review(v_member_id, v_review_id);
        RAISE EXCEPTION 'delete_review accepted an already deleted review'
            USING ERRCODE = 'P0002';
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS v_error_state = RETURNED_SQLSTATE,
            v_error_message = MESSAGE_TEXT;
        IF v_error_state = 'P0001'
            AND v_error_message = 'The selected review does not exist.' THEN
            RAISE NOTICE 'PASS: already deleted review rejected with expected SQLSTATE and message';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: already deleted review: got [%] "%"',
                v_error_state, v_error_message;
            v_failed := v_failed + 1;
        END IF;
    END;
    SELECT * INTO v_other_after FROM public.review WHERE id = v_other_review_id;
    SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
    INTO v_other_comments_after
    FROM public.comment AS c WHERE c.review_id = v_other_review_id;
    IF NOT EXISTS (SELECT 1 FROM public.review WHERE id IN
        (v_review_id, v_no_comment_review_id))
        AND v_other_after IS NOT DISTINCT FROM v_other_original
        AND v_other_comments_after = v_other_comments_before THEN
        RAISE NOTICE 'PASS: repeated deletion left remaining records unchanged';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: repeated deletion changed remaining records';
        v_failed := v_failed + 1;
    END IF;

    -- The completed purchase still qualifies the member for a new review.
    v_replacement_id := NULL;
    BEGIN
        SELECT public.create_review(v_member_id, v_product_id, 4, 'Replacement review')
        INTO v_replacement_id;
        IF v_replacement_id IS NOT NULL AND v_replacement_id <> v_review_id
            AND EXISTS (SELECT 1 FROM public.review
                WHERE id = v_replacement_id AND member_id = v_member_id
                    AND product_id = v_product_id AND rating = 4
                    AND review_text = 'Replacement review') THEN
            RAISE NOTICE 'PASS: completed purchaser created a new review for same product';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: replacement review was not created correctly';
            v_failed := v_failed + 1;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: creating replacement review: %', SQLERRM;
        v_failed := v_failed + 1;
    END;

    RAISE NOTICE 'DELETE_REVIEW TEST SUMMARY: % passed, % failed', v_passed, v_failed;
END;
$$ LANGUAGE PLPGSQL;

ROLLBACK;
