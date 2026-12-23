-- ============================================
-- GET_COMMENTS FUNCTION TESTS
-- ============================================
-- All fixtures are rolled back. SERIAL sequence values are not rolled back.

BEGIN;

DO $$
DECLARE
    v_suffix TEXT := txid_current()::TEXT;
    v_author_id INTEGER;
    v_commenter_id INTEGER;
    v_other_member_id INTEGER;
    v_product_id INTEGER;
    v_other_product_id INTEGER;
    v_review_id INTEGER;
    v_other_review_id INTEGER;
    v_empty_review_id INTEGER;
    v_parent_id INTEGER;
    v_author_reply_id INTEGER;
    v_nested_id INTEGER;
    v_deleted_id INTEGER;
    v_child_id INTEGER;
    v_other_top_id INTEGER;
    v_unrelated_id INTEGER;
    v_bad_member INTEGER;
    v_bad_review INTEGER;
    v_deleted_at TIMESTAMP WITHOUT TIME ZONE := TIMESTAMP '2025-01-08 10:00:00';
    v_ids INTEGER[] := ARRAY[]::INTEGER[];
    v_count INTEGER := 0;
    v_last_created_at TIMESTAMP WITHOUT TIME ZONE;
    v_last_id INTEGER;
    v_sorted BOOLEAN := TRUE;
    v_reviews_before JSONB;
    v_reviews_after JSONB;
    v_comments_before JSONB;
    v_comments_after JSONB;
    v_row RECORD;
    v_test RECORD;
    v_error_state TEXT;
    v_error_message TEXT;
    v_passed INTEGER := 0;
    v_failed INTEGER := 0;
BEGIN
    -- Use transaction-only members and products, never customer/Postman rows.
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('gc_author_' || v_suffix, 'gc_author_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'M')
    RETURNING id INTO v_author_id;
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('gc_commenter_' || v_suffix, 'gc_commenter_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'F')
    RETURNING id INTO v_commenter_id;
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('gc_other_' || v_suffix, 'gc_other_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'M')
    RETURNING id INTO v_other_member_id;

    INSERT INTO public.product (name, unit_price)
    VALUES ('Get Comments Test Product', 10.00) RETURNING id INTO v_product_id;
    INSERT INTO public.product (name, unit_price)
    VALUES ('Other Get Comments Test Product', 20.00)
    RETURNING id INTO v_other_product_id;

    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (v_author_id, v_product_id, 4, 'Review with nested comments')
    RETURNING id INTO v_review_id;
    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (v_other_member_id, v_other_product_id, 5, 'Unrelated review')
    RETURNING id INTO v_other_review_id;
    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (v_author_id, v_other_product_id, 3, 'Review without comments')
    RETURNING id INTO v_empty_review_id;

    -- Fixed times make ordering testable. The nested and second top-level
    -- comments share a timestamp, so comment ID must break the tie.
    INSERT INTO public.comment (review_id, member_id, comment_text, created_at)
    VALUES (v_review_id, v_commenter_id, 'Top-level comment',
        TIMESTAMP '2025-01-01 10:00:00') RETURNING id INTO v_parent_id;
    INSERT INTO public.comment (review_id, member_id, parent_comment_id,
        comment_text, created_at)
    VALUES (v_review_id, v_author_id, v_parent_id, 'Author reply',
        TIMESTAMP '2025-01-02 10:00:00') RETURNING id INTO v_author_reply_id;
    INSERT INTO public.comment (review_id, member_id, parent_comment_id,
        comment_text, created_at)
    VALUES (v_review_id, v_other_member_id, v_author_reply_id, 'Nested reply',
        TIMESTAMP '2025-01-03 10:00:00') RETURNING id INTO v_nested_id;
    INSERT INTO public.comment (review_id, member_id, comment_text, created_at)
    VALUES (v_review_id, v_other_member_id, 'Second top-level comment',
        TIMESTAMP '2025-01-03 10:00:00') RETURNING id INTO v_other_top_id;
    INSERT INTO public.comment (review_id, member_id, parent_comment_id,
        comment_text, created_at, is_deleted, deleted_at)
    VALUES (v_review_id, v_commenter_id, v_nested_id, NULL,
        TIMESTAMP '2025-01-04 10:00:00', TRUE, v_deleted_at)
    RETURNING id INTO v_deleted_id;
    INSERT INTO public.comment (review_id, member_id, parent_comment_id,
        comment_text, created_at)
    VALUES (v_review_id, v_other_member_id, v_deleted_id, 'Existing child',
        TIMESTAMP '2025-01-05 10:00:00') RETURNING id INTO v_child_id;
    INSERT INTO public.comment (review_id, member_id, comment_text, created_at)
    VALUES (v_other_review_id, v_author_id, 'Unrelated comment',
        TIMESTAMP '2025-01-01 10:00:00') RETURNING id INTO v_unrelated_id;

    SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY r.id), '[]'::JSONB)
    INTO v_reviews_before FROM public.review AS r
    WHERE r.id IN (v_review_id, v_other_review_id, v_empty_review_id);
    SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
    INTO v_comments_before FROM public.comment AS c
    WHERE c.review_id IN (v_review_id, v_other_review_id, v_empty_review_id);

    FOR v_row IN SELECT * FROM public.get_comments(v_author_id, v_review_id) LOOP
        v_count := v_count + 1;
        v_ids := array_append(v_ids, v_row.comment_id);
        IF v_row.review_id <> v_review_id THEN
            v_sorted := FALSE;
        END IF;
        IF v_last_created_at IS NOT NULL AND
            (v_row.created_at < v_last_created_at OR
                (v_row.created_at = v_last_created_at AND v_row.comment_id < v_last_id)) THEN
            v_sorted := FALSE;
        END IF;
        v_last_created_at := v_row.created_at;
        v_last_id := v_row.comment_id;
    END LOOP;

    IF v_count = 6 AND v_ids @> ARRAY[v_parent_id, v_author_reply_id,
        v_nested_id, v_other_top_id, v_deleted_id, v_child_id] THEN
        RAISE NOTICE 'PASS: all six selected-review comments and replies returned';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: selected-review comment count or IDs';
        v_failed := v_failed + 1;
    END IF;

    IF v_sorted AND v_ids = ARRAY[v_parent_id, v_author_reply_id,
        v_nested_id, v_other_top_id, v_deleted_id, v_child_id] THEN
        RAISE NOTICE 'PASS: created_at and comment ID ordering is deterministic';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: created_at or comment ID ordering';
        v_failed := v_failed + 1;
    END IF;

    IF v_nested_id < v_other_top_id AND v_ids[3] = v_nested_id
        AND v_ids[4] = v_other_top_id THEN
        RAISE NOTICE 'PASS: identical timestamps sorted by comment ID';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: comment ID tie-breaker';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_comments(v_author_id, v_review_id) AS gc
        WHERE gc.comment_id = v_parent_id AND gc.review_id = v_review_id
            AND gc.member_id = v_commenter_id
            AND gc.username = 'gc_commenter_' || v_suffix
            AND gc.parent_comment_id IS NULL
            AND gc.comment_text = 'Top-level comment'
            AND gc.created_at = TIMESTAMP '2025-01-01 10:00:00'
            AND gc.is_deleted = FALSE AND gc.deleted_at IS NULL
            AND gc.can_reply = TRUE AND gc.can_delete = FALSE
    ) THEN
        RAISE NOTICE 'PASS: top-level comment fields, username and permissions';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: top-level comment fields or username';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_comments(v_author_id, v_review_id) AS gc
        WHERE gc.comment_id = v_author_reply_id AND gc.review_id = v_review_id
            AND gc.member_id = v_author_id AND gc.username = 'gc_author_' || v_suffix
            AND gc.parent_comment_id = v_parent_id AND gc.comment_text = 'Author reply'
            AND gc.created_at = TIMESTAMP '2025-01-02 10:00:00'
            AND gc.is_deleted = FALSE AND gc.deleted_at IS NULL
            AND gc.can_reply = FALSE AND gc.can_delete = TRUE
    ) THEN
        RAISE NOTICE 'PASS: author reply fields and own-comment permissions';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: author reply fields or permissions';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_comments(v_author_id, v_review_id) AS gc
        WHERE gc.comment_id = v_nested_id AND gc.member_id = v_other_member_id
            AND gc.username = 'gc_other_' || v_suffix
            AND gc.parent_comment_id = v_author_reply_id
            AND gc.comment_text = 'Nested reply'
            AND gc.created_at = TIMESTAMP '2025-01-03 10:00:00'
            AND gc.is_deleted = FALSE AND gc.deleted_at IS NULL
            AND gc.can_reply = TRUE AND gc.can_delete = FALSE
    ) THEN
        RAISE NOTICE 'PASS: nested reply fields and parent relationship';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: nested reply fields or parent relationship';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_comments(v_author_id, v_review_id) AS gc
        WHERE gc.comment_id = v_deleted_id AND gc.review_id = v_review_id
            AND gc.member_id = v_commenter_id
            AND gc.username = 'gc_commenter_' || v_suffix
            AND gc.parent_comment_id = v_nested_id AND gc.comment_text IS NULL
            AND gc.created_at = TIMESTAMP '2025-01-04 10:00:00'
            AND gc.is_deleted = TRUE AND gc.deleted_at = v_deleted_at
            AND gc.can_reply = FALSE AND gc.can_delete = FALSE
    ) THEN
        RAISE NOTICE 'PASS: soft-deleted parent retained with NULL text and deletion time';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: soft-deleted parent fields or permissions';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_comments(v_author_id, v_review_id) AS gc
        WHERE gc.comment_id = v_child_id AND gc.review_id = v_review_id
            AND gc.member_id = v_other_member_id
            AND gc.username = 'gc_other_' || v_suffix
            AND gc.parent_comment_id = v_deleted_id
            AND gc.comment_text = 'Existing child'
            AND gc.created_at = TIMESTAMP '2025-01-05 10:00:00'
            AND gc.is_deleted = FALSE AND gc.deleted_at IS NULL
            AND gc.can_reply = TRUE AND gc.can_delete = FALSE
    ) THEN
        RAISE NOTICE 'PASS: reply to deleted parent remains accessible';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: reply to deleted parent is missing';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_comments(v_author_id, v_review_id) AS gc
        WHERE gc.comment_id = v_other_top_id AND gc.review_id = v_review_id
            AND gc.member_id = v_other_member_id
            AND gc.username = 'gc_other_' || v_suffix
            AND gc.parent_comment_id IS NULL
            AND gc.comment_text = 'Second top-level comment'
            AND gc.created_at = TIMESTAMP '2025-01-03 10:00:00'
            AND gc.is_deleted = FALSE AND gc.deleted_at IS NULL
            AND gc.can_reply = TRUE AND gc.can_delete = FALSE
    ) THEN
        RAISE NOTICE 'PASS: second top-level comment has all returned fields';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: second top-level comment fields';
        v_failed := v_failed + 1;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM public.get_comments(v_author_id, v_review_id)
        WHERE comment_id = v_unrelated_id OR review_id = v_other_review_id
    ) AND EXISTS (
        SELECT 1 FROM public.get_comments(v_author_id, v_other_review_id)
        WHERE comment_id = v_unrelated_id
    ) THEN
        RAISE NOTICE 'PASS: comments from another review are excluded';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: unrelated review filtering';
        v_failed := v_failed + 1;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM public.get_comments(v_author_id, v_empty_review_id)) THEN
        RAISE NOTICE 'PASS: review without comments returns an empty result';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: review without comments returned rows';
        v_failed := v_failed + 1;
    END IF;

    -- The same rows expose different permissions to different members.
    IF EXISTS (
        SELECT 1 FROM public.get_comments(v_commenter_id, v_review_id)
        WHERE comment_id = v_parent_id AND can_reply = TRUE AND can_delete = TRUE
    ) THEN
        RAISE NOTICE 'PASS: non-review author may reply to and delete own active comment';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: non-review author own-comment permissions';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_comments(v_commenter_id, v_review_id)
        WHERE comment_id = v_author_reply_id
            AND can_reply = TRUE AND can_delete = FALSE
    ) THEN
        RAISE NOTICE 'PASS: non-review author may reply to another active comment';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: non-review author other-comment permissions';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_comments(v_other_member_id, v_review_id)
        WHERE comment_id = v_nested_id AND can_reply = TRUE AND can_delete = TRUE
    ) AND EXISTS (
        SELECT 1 FROM public.get_comments(v_other_member_id, v_review_id)
        WHERE comment_id = v_parent_id AND can_reply = TRUE AND can_delete = FALSE
    ) THEN
        RAISE NOTICE 'PASS: third member permissions change with comment ownership';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: third member permission indicators';
        v_failed := v_failed + 1;
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.get_comments(v_commenter_id, v_review_id)
        WHERE comment_id = v_deleted_id AND can_reply = FALSE AND can_delete = FALSE
    ) THEN
        RAISE NOTICE 'PASS: deleted comment owner cannot reply or delete again';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: deleted comment owner permissions';
        v_failed := v_failed + 1;
    END IF;

    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_member FROM public.member;
    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_review FROM public.review;
    FOR v_test IN
        SELECT * FROM (VALUES
            ('invalid member ID', v_bad_member, v_review_id,
                'Your account could not be found. Please log in again.'),
            ('NULL member ID', NULL::INTEGER, v_review_id,
                'Your account could not be found. Please log in again.'),
            ('nonexistent review ID', v_author_id, v_bad_review,
                'The selected review does not exist.'),
            ('NULL review ID', v_author_id, NULL::INTEGER,
                'Please select a review to view comments.')
        ) AS tests(name, member_id, review_id, expected_message)
    LOOP
        BEGIN
            PERFORM * FROM public.get_comments(v_test.member_id, v_test.review_id);
            RAISE EXCEPTION 'get_comments unexpectedly accepted %', v_test.name
                USING ERRCODE = 'P0002';
        EXCEPTION WHEN OTHERS THEN
            GET STACKED DIAGNOSTICS v_error_state = RETURNED_SQLSTATE,
                v_error_message = MESSAGE_TEXT;
            IF v_error_state = 'P0001' AND v_error_message = v_test.expected_message THEN
                RAISE NOTICE 'PASS: % rejected with expected SQLSTATE and message', v_test.name;
                v_passed := v_passed + 1;
            ELSE
                RAISE NOTICE 'FAIL: %: expected [P0001] "%", got [%] "%"',
                    v_test.name, v_test.expected_message, v_error_state, v_error_message;
                v_failed := v_failed + 1;
            END IF;
        END;
    END LOOP;

    SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY r.id), '[]'::JSONB)
    INTO v_reviews_after FROM public.review AS r
    WHERE r.id IN (v_review_id, v_other_review_id, v_empty_review_id);
    SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
    INTO v_comments_after FROM public.comment AS c
    WHERE c.review_id IN (v_review_id, v_other_review_id, v_empty_review_id);
    IF v_reviews_after = v_reviews_before AND v_comments_after = v_comments_before THEN
        RAISE NOTICE 'PASS: retrieval and rejected calls did not modify fixture records';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: retrieval modified a review or comment';
        v_failed := v_failed + 1;
    END IF;

    RAISE NOTICE 'GET_COMMENTS TEST SUMMARY: % passed, % failed', v_passed, v_failed;
END;
$$ LANGUAGE PLPGSQL;

ROLLBACK;
