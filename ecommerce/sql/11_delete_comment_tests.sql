-- ============================================
-- DELETE_COMMENT FUNCTION TESTS
-- ============================================
-- All fixtures are rolled back. SERIAL sequence values are not rolled back.

BEGIN;

DO $$
DECLARE
    v_suffix TEXT := txid_current()::TEXT;
    v_author_id INTEGER;
    v_owner_id INTEGER;
    v_other_id INTEGER;
    v_product_id INTEGER;
    v_other_product_id INTEGER;
    v_review_id INTEGER;
    v_other_review_id INTEGER;
    v_parent_id INTEGER;
    v_reply_id INTEGER;
    v_nested_id INTEGER;
    v_unrelated_id INTEGER;
    v_other_comment_id INTEGER;
    v_new_reply_id INTEGER;
    v_returned_id INTEGER;
    v_bad_member INTEGER;
    v_bad_comment INTEGER;
    v_started_at TIMESTAMP WITHOUT TIME ZONE;
    v_finished_at TIMESTAMP WITHOUT TIME ZONE;
    v_parent_before public.comment%ROWTYPE;
    v_reply_before public.comment%ROWTYPE;
    v_parent_after public.comment%ROWTYPE;
    v_reply_after public.comment%ROWTYPE;
    v_reviews_before JSONB;
    v_reviews_after JSONB;
    v_comments_before JSONB;
    v_comments_after JSONB;
    v_unrelated_before JSONB;
    v_unrelated_after JSONB;
    v_test RECORD;
    v_error_state TEXT;
    v_error_message TEXT;
    v_passed INTEGER := 0;
    v_failed INTEGER := 0;
BEGIN

    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('dc_author_' || v_suffix, 'dc_author_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'M')
    RETURNING id INTO v_author_id;
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('dc_owner_' || v_suffix, 'dc_owner_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'F')
    RETURNING id INTO v_owner_id;
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('dc_other_' || v_suffix, 'dc_other_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'M')
    RETURNING id INTO v_other_id;

    INSERT INTO public.product (name, unit_price)
    VALUES ('Delete Comment Test Product', 10.00) RETURNING id INTO v_product_id;
    INSERT INTO public.product (name, unit_price)
    VALUES ('Other Delete Comment Test Product', 20.00)
    RETURNING id INTO v_other_product_id;

    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (v_author_id, v_product_id, 4, 'Review with comment deletion tests')
    RETURNING id INTO v_review_id;
    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (v_other_id, v_other_product_id, 5, 'Unrelated review')
    RETURNING id INTO v_other_review_id;

    INSERT INTO public.comment (review_id, member_id, comment_text)
    VALUES (v_review_id, v_owner_id, 'Parent to soft-delete')
    RETURNING id INTO v_parent_id;
    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (v_review_id, v_author_id, v_parent_id, 'Author reply to soft-delete')
    RETURNING id INTO v_reply_id;
    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (v_review_id, v_other_id, v_reply_id, 'Nested reply to preserve')
    RETURNING id INTO v_nested_id;
    INSERT INTO public.comment (review_id, member_id, comment_text)
    VALUES (v_review_id, v_other_id, 'Unrelated comment on same review')
    RETURNING id INTO v_unrelated_id;
    INSERT INTO public.comment (review_id, member_id, comment_text)
    VALUES (v_other_review_id, v_owner_id, 'Comment on unrelated review')
    RETURNING id INTO v_other_comment_id;

    SELECT * INTO v_parent_before FROM public.comment WHERE id = v_parent_id;
    SELECT * INTO v_reply_before FROM public.comment WHERE id = v_reply_id;
    SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY r.id), '[]'::JSONB)
    INTO v_reviews_before FROM public.review AS r
    WHERE r.id IN (v_review_id, v_other_review_id);
    SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
    INTO v_comments_before FROM public.comment AS c
    WHERE c.review_id IN (v_review_id, v_other_review_id);
    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_member FROM public.member;
    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_comment FROM public.comment;

    FOR v_test IN
        SELECT * FROM (VALUES
            ('invalid member ID', v_bad_member, v_parent_id,
                'Your account could not be found. Please log in again.'),
            ('NULL member ID', NULL::INTEGER, v_parent_id,
                'Your account could not be found. Please log in again.'),
            ('nonexistent comment ID', v_owner_id, v_bad_comment,
                'The selected comment does not exist.'),
            ('NULL comment ID', v_owner_id, NULL::INTEGER,
                'Please select a comment to delete.'),
            ('another member comment', v_other_id, v_parent_id,
                'You can only delete your own comments.'),
            ('review author deleting another member comment', v_author_id, v_parent_id,
                'You can only delete your own comments.')
        ) AS tests(name, member_id, comment_id, expected_message)
    LOOP
        BEGIN
            PERFORM public.delete_comment(v_test.member_id, v_test.comment_id);
            RAISE EXCEPTION 'delete_comment unexpectedly accepted %', v_test.name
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
        INTO v_reviews_after FROM public.review AS r
        WHERE r.id IN (v_review_id, v_other_review_id);
        SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
        INTO v_comments_after FROM public.comment AS c
        WHERE c.review_id IN (v_review_id, v_other_review_id);
        IF v_reviews_after = v_reviews_before AND v_comments_after = v_comments_before THEN
            RAISE NOTICE 'PASS: % left all fixture records unchanged', v_test.name;
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: % changed a fixture record', v_test.name;
            v_failed := v_failed + 1;
        END IF;
    END LOOP;

    v_started_at := clock_timestamp();
    BEGIN
        SELECT public.delete_comment(v_owner_id, v_parent_id) INTO v_returned_id;
        v_finished_at := clock_timestamp();
        IF v_returned_id = v_parent_id THEN
            RAISE NOTICE 'PASS: owner deleted top-level comment and received its ID';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: top-level deletion returned wrong ID';
            v_failed := v_failed + 1;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: top-level deletion: %', SQLERRM;
        v_failed := v_failed + 1;
    END;

    SELECT * INTO v_parent_after FROM public.comment WHERE id = v_parent_id;
    IF v_parent_after.id = v_parent_before.id
        AND v_parent_after.review_id = v_parent_before.review_id
        AND v_parent_after.member_id = v_parent_before.member_id
        AND v_parent_after.parent_comment_id IS NOT DISTINCT FROM v_parent_before.parent_comment_id
        AND v_parent_after.created_at = v_parent_before.created_at
        AND v_parent_after.is_deleted = TRUE AND v_parent_after.comment_text IS NULL
        AND v_parent_after.deleted_at BETWEEN v_started_at AND v_finished_at THEN
        RAISE NOTICE 'PASS: top-level soft deletion changed only text and deletion state';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: top-level soft deletion state or preserved columns';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (SELECT 1 FROM public.comment AS c WHERE c.id = v_reply_id
        AND c.parent_comment_id = v_parent_id AND c.is_deleted = FALSE)
        AND EXISTS (SELECT 1 FROM public.comment AS c WHERE c.id = v_nested_id
            AND c.parent_comment_id = v_reply_id AND c.is_deleted = FALSE) THEN
        RAISE NOTICE 'PASS: existing reply and nested reply remain linked';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: existing reply or nested reply link changed';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (SELECT 1 FROM public.get_comments(v_owner_id, v_review_id) AS gc
        WHERE gc.comment_id = v_parent_id AND gc.comment_text IS NULL
            AND gc.is_deleted = TRUE AND gc.deleted_at = v_parent_after.deleted_at
            AND gc.can_reply = FALSE AND gc.can_delete = FALSE)
        AND EXISTS (SELECT 1 FROM public.get_comments(v_owner_id, v_review_id) AS gc
            WHERE gc.comment_id = v_reply_id AND gc.parent_comment_id = v_parent_id)
        AND EXISTS (SELECT 1 FROM public.get_comments(v_owner_id, v_review_id) AS gc
            WHERE gc.comment_id = v_nested_id AND gc.parent_comment_id = v_reply_id) THEN
        RAISE NOTICE 'PASS: get_comments keeps deleted parent and visible descendants';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: get_comments deleted state or descendant retrieval';
        v_failed := v_failed + 1;
    END IF;

    SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
    INTO v_comments_before FROM public.comment AS c WHERE c.review_id = v_review_id;
    BEGIN
        PERFORM public.create_comment(v_other_id, v_review_id,
            'Rejected reply to deleted parent', v_parent_id);
        RAISE EXCEPTION 'create_comment unexpectedly accepted deleted parent'
            USING ERRCODE = 'P0002';
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS v_error_state = RETURNED_SQLSTATE,
            v_error_message = MESSAGE_TEXT;
        IF v_error_state = 'P0001'
            AND v_error_message = 'You cannot reply to a deleted comment.' THEN
            RAISE NOTICE 'PASS: create_comment rejects a direct reply to deleted parent';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: direct reply rejection: [%] "%"',
                v_error_state, v_error_message;
            v_failed := v_failed + 1;
        END IF;
    END;
    SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
    INTO v_comments_after FROM public.comment AS c WHERE c.review_id = v_review_id;
    IF v_comments_after = v_comments_before THEN
        RAISE NOTICE 'PASS: rejected reply changed no comments';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: rejected reply changed comments';
        v_failed := v_failed + 1;
    END IF;

    BEGIN
        SELECT public.create_comment(v_owner_id, v_review_id,
            'Reply to active descendant', v_reply_id) INTO v_new_reply_id;
        IF EXISTS (SELECT 1 FROM public.comment AS c WHERE c.id = v_new_reply_id
            AND c.parent_comment_id = v_reply_id AND c.member_id = v_owner_id
            AND c.is_deleted = FALSE) THEN
            RAISE NOTICE 'PASS: member can reply to active descendant of deleted comment';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: reply to active descendant was not linked';
            v_failed := v_failed + 1;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: reply to active descendant: %', SQLERRM;
        v_failed := v_failed + 1;
    END;

    v_started_at := clock_timestamp();
    BEGIN
        SELECT public.delete_comment(v_author_id, v_reply_id) INTO v_returned_id;
        v_finished_at := clock_timestamp();
        IF v_returned_id = v_reply_id THEN
            RAISE NOTICE 'PASS: owner deleted an existing reply and received its ID';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: reply deletion returned wrong ID';
            v_failed := v_failed + 1;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: reply deletion: %', SQLERRM;
        v_failed := v_failed + 1;
    END;

    SELECT * INTO v_reply_after FROM public.comment WHERE id = v_reply_id;
    IF v_reply_after.id = v_reply_before.id
        AND v_reply_after.review_id = v_reply_before.review_id
        AND v_reply_after.member_id = v_reply_before.member_id
        AND v_reply_after.parent_comment_id = v_reply_before.parent_comment_id
        AND v_reply_after.created_at = v_reply_before.created_at
        AND v_reply_after.is_deleted = TRUE AND v_reply_after.comment_text IS NULL
        AND v_reply_after.deleted_at BETWEEN v_started_at AND v_finished_at THEN
        RAISE NOTICE 'PASS: reply soft deletion preserved identity, parent and creation time';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: reply soft deletion state or preserved columns';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (SELECT 1 FROM public.comment WHERE id = v_nested_id
        AND parent_comment_id = v_reply_id AND is_deleted = FALSE)
        AND EXISTS (SELECT 1 FROM public.comment WHERE id = v_new_reply_id
            AND parent_comment_id = v_reply_id AND is_deleted = FALSE)
        AND EXISTS (SELECT 1 FROM public.get_comments(v_other_id, v_review_id) AS gc
            WHERE gc.comment_id = v_reply_id AND gc.comment_text IS NULL
                AND gc.can_reply = FALSE AND gc.can_delete = FALSE) THEN
        RAISE NOTICE 'PASS: deleted reply and active descendants remain retrievable';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: deleted reply or active descendants';
        v_failed := v_failed + 1;
    END IF;

    SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
    INTO v_comments_before FROM public.comment AS c
    WHERE c.review_id IN (v_review_id, v_other_review_id);
    BEGIN
        PERFORM public.delete_comment(v_owner_id, v_parent_id);
        RAISE EXCEPTION 'delete_comment unexpectedly accepted repeated deletion'
            USING ERRCODE = 'P0002';
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS v_error_state = RETURNED_SQLSTATE,
            v_error_message = MESSAGE_TEXT;
        IF v_error_state = 'P0001'
            AND v_error_message = 'This comment has already been deleted.' THEN
            RAISE NOTICE 'PASS: repeated deletion rejected with exact SQLSTATE and message';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: repeated deletion: [%] "%"', v_error_state, v_error_message;
            v_failed := v_failed + 1;
        END IF;
    END;
    SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
    INTO v_comments_after FROM public.comment AS c
    WHERE c.review_id IN (v_review_id, v_other_review_id);
    IF v_comments_after = v_comments_before THEN
        RAISE NOTICE 'PASS: repeated deletion left all comments unchanged';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: repeated deletion changed comments';
        v_failed := v_failed + 1;
    END IF;

    SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY r.id), '[]'::JSONB)
    INTO v_reviews_after FROM public.review AS r
    WHERE r.id IN (v_review_id, v_other_review_id);
    SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
    INTO v_unrelated_before FROM public.comment AS c
    WHERE c.id = v_other_comment_id;
    IF v_reviews_after = v_reviews_before
        AND EXISTS (SELECT 1 FROM public.comment WHERE id = v_unrelated_id
            AND comment_text = 'Unrelated comment on same review' AND is_deleted = FALSE)
        AND EXISTS (SELECT 1 FROM public.comment WHERE id = v_other_comment_id
            AND comment_text = 'Comment on unrelated review' AND is_deleted = FALSE) THEN
        RAISE NOTICE 'PASS: comment deletion left reviews and unrelated comments unchanged';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: unrelated review or comment changed';
        v_failed := v_failed + 1;
    END IF;

    BEGIN
        SELECT public.delete_review(v_author_id, v_review_id) INTO v_returned_id;
        IF v_returned_id = v_review_id THEN
            RAISE NOTICE 'PASS: review owner permanently deleted the review';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: delete_review returned wrong ID';
            v_failed := v_failed + 1;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: review deletion: %', SQLERRM;
        v_failed := v_failed + 1;
    END;

    IF NOT EXISTS (SELECT 1 FROM public.review WHERE id = v_review_id)
        AND NOT EXISTS (SELECT 1 FROM public.comment WHERE review_id = v_review_id)
        AND NOT EXISTS (SELECT 1 FROM public.comment WHERE id IN
            (v_parent_id, v_reply_id, v_nested_id, v_unrelated_id, v_new_reply_id)) THEN
        RAISE NOTICE 'PASS: review cascade removed active, deleted and nested comments';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: review cascade left a comment or reply';
        v_failed := v_failed + 1;
    END IF;

    SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
    INTO v_unrelated_after FROM public.comment AS c
    WHERE c.id = v_other_comment_id;
    IF EXISTS (SELECT 1 FROM public.review WHERE id = v_other_review_id)
        AND v_unrelated_after = v_unrelated_before
        AND NOT EXISTS (SELECT 1 FROM public.comment WHERE id = v_unrelated_id) THEN
        RAISE NOTICE 'PASS: unrelated review and its comment remain unchanged';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: unrelated review or comment was affected';
        v_failed := v_failed + 1;
    END IF;

    RAISE NOTICE 'DELETE_COMMENT TEST SUMMARY: % passed, % failed', v_passed, v_failed;
END;
$$;

ROLLBACK;
