-- ============================================
-- CREATE_COMMENT FUNCTION TESTS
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
    v_parent_id INTEGER;
    v_author_reply_id INTEGER;
    v_existing_reply_id INTEGER;
    v_deleted_parent_id INTEGER;
    v_other_parent_id INTEGER;
    v_nested_id INTEGER;
    v_returned_id INTEGER;
    v_bad_member INTEGER;
    v_bad_review INTEGER;
    v_bad_parent INTEGER;
    v_reviews_original JSONB;
    v_reviews_before JSONB;
    v_reviews_after JSONB;
    v_comments_before JSONB;
    v_comments_after JSONB;
    v_existing_comments JSONB;
    v_existing_comments_after JSONB;
    v_test RECORD;
    v_error_state TEXT;
    v_error_message TEXT;
    v_passed INTEGER := 0;
    v_failed INTEGER := 0;
BEGIN
    -- Transaction-only members, products and reviews avoid customer fixtures.
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('cc_author_' || v_suffix, 'cc_author_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'M')
    RETURNING id INTO v_author_id;
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('cc_commenter_' || v_suffix, 'cc_commenter_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'F')
    RETURNING id INTO v_commenter_id;
    INSERT INTO public.member (username, email, dob, password, role, gender)
    VALUES ('cc_other_' || v_suffix, 'cc_other_' || v_suffix || '@test.local',
        DATE '2000-01-01', 'test-only', 2, 'M')
    RETURNING id INTO v_other_member_id;

    INSERT INTO public.product (name, unit_price)
    VALUES ('Create Comment Test Product', 10.00) RETURNING id INTO v_product_id;
    INSERT INTO public.product (name, unit_price)
    VALUES ('Other Create Comment Test Product', 20.00)
    RETURNING id INTO v_other_product_id;

    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (v_author_id, v_product_id, 4, 'Review for comment tests')
    RETURNING id INTO v_review_id;
    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (v_other_member_id, v_other_product_id, 5, 'Other review')
    RETURNING id INTO v_other_review_id;

    -- Existing rows provide stable parents for positive and negative tests.
    INSERT INTO public.comment (review_id, member_id, comment_text)
    VALUES (v_review_id, v_commenter_id, 'Existing parent')
    RETURNING id INTO v_parent_id;
    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (v_review_id, v_author_id, v_parent_id, 'Existing author reply')
    RETURNING id INTO v_author_reply_id;
    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (v_review_id, v_other_member_id, v_author_reply_id, 'Existing nested reply')
    RETURNING id INTO v_existing_reply_id;
    INSERT INTO public.comment (review_id, member_id, comment_text, is_deleted, deleted_at)
    VALUES (v_review_id, v_other_member_id, NULL, TRUE, clock_timestamp())
    RETURNING id INTO v_deleted_parent_id;
    INSERT INTO public.comment (review_id, member_id, comment_text)
    VALUES (v_other_review_id, v_author_id, 'Parent on another review')
    RETURNING id INTO v_other_parent_id;

    SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY r.id), '[]'::JSONB)
    INTO v_reviews_original
    FROM public.review AS r WHERE r.id IN (v_review_id, v_other_review_id);
    SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
    INTO v_existing_comments
    FROM public.comment AS c
    WHERE c.id IN (v_parent_id, v_author_reply_id, v_existing_reply_id,
        v_deleted_parent_id, v_other_parent_id);

    -- Explicit NULL creates a top-level comment and returns its new ID.
    v_returned_id := NULL;
    BEGIN
        SELECT public.create_comment(v_commenter_id, v_review_id,
            'New top-level comment', NULL) INTO v_returned_id;
        IF v_returned_id IS NOT NULL AND EXISTS (
            SELECT 1 FROM public.comment AS c
            WHERE c.id = v_returned_id AND c.review_id = v_review_id
                AND c.member_id = v_commenter_id AND c.parent_comment_id IS NULL
                AND c.comment_text = 'New top-level comment'
        ) THEN
            RAISE NOTICE 'PASS: top-level comment returned ID and stored details';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: top-level comment ID or stored details';
            v_failed := v_failed + 1;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: top-level comment: %', SQLERRM;
        v_failed := v_failed + 1;
    END;
    IF EXISTS (
        SELECT 1 FROM public.comment AS c WHERE c.id = v_returned_id
            AND c.created_at = transaction_timestamp()::TIMESTAMP
            AND c.is_deleted = FALSE AND c.deleted_at IS NULL
    ) THEN
        RAISE NOTICE 'PASS: created_at and deletion-state defaults';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: created_at or deletion-state defaults';
        v_failed := v_failed + 1;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM public.sale_order AS so
        JOIN public.sale_order_item AS soi ON soi.sale_order_id = so.id
        WHERE so.member_id = v_commenter_id AND soi.product_id = v_product_id
    ) AND EXISTS (
        SELECT 1 FROM public.comment WHERE id = v_returned_id
    ) THEN
        RAISE NOTICE 'PASS: commenter did not need to purchase the product';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: no-purchase commenting';
        v_failed := v_failed + 1;
    END IF;

    -- The three-argument call verifies the parent parameter defaults to NULL.
    BEGIN
        SELECT public.create_comment(v_other_member_id, v_review_id,
            'Omitted parent') INTO v_returned_id;
        IF EXISTS (
            SELECT 1 FROM public.comment WHERE id = v_returned_id
                AND parent_comment_id IS NULL AND comment_text = 'Omitted parent'
        ) THEN
            RAISE NOTICE 'PASS: omitted parent_comment_id defaults to NULL';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: omitted parent_comment_id';
            v_failed := v_failed + 1;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: omitted parent_comment_id: %', SQLERRM;
        v_failed := v_failed + 1;
    END;

    BEGIN
        SELECT public.create_comment(v_other_member_id, v_review_id,
            'Reply to another member', v_parent_id) INTO v_returned_id;
        IF EXISTS (
            SELECT 1 FROM public.comment WHERE id = v_returned_id
                AND member_id = v_other_member_id AND parent_comment_id = v_parent_id
                AND review_id = v_review_id
        ) THEN
            RAISE NOTICE 'PASS: reply to another member comment';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: reply to another member comment';
            v_failed := v_failed + 1;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: reply to another member comment: %', SQLERRM;
        v_failed := v_failed + 1;
    END;

    BEGIN
        SELECT public.create_comment(v_author_id, v_review_id,
            'Author reply to other member', v_parent_id) INTO v_returned_id;
        IF EXISTS (
            SELECT 1 FROM public.comment WHERE id = v_returned_id
                AND member_id = v_author_id AND parent_comment_id = v_parent_id
                AND review_id = v_review_id
        ) THEN
            RAISE NOTICE 'PASS: review author replied to another member';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: review author reply to another member';
            v_failed := v_failed + 1;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: review author reply: %', SQLERRM;
        v_failed := v_failed + 1;
    END;

    BEGIN
        SELECT public.create_comment(v_commenter_id, v_review_id,
            'Nested reply', v_author_reply_id) INTO v_nested_id;
        IF EXISTS (
            SELECT 1 FROM public.comment AS c
            JOIN public.comment AS parent ON parent.id = c.parent_comment_id
            WHERE c.id = v_nested_id AND c.review_id = v_review_id
                AND c.parent_comment_id = v_author_reply_id
                AND parent.parent_comment_id = v_parent_id
        ) THEN
            RAISE NOTICE 'PASS: multi-level nested reply';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: multi-level nested reply';
            v_failed := v_failed + 1;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: multi-level nested reply: %', SQLERRM;
        v_failed := v_failed + 1;
    END;

    BEGIN
        SELECT public.create_comment(v_commenter_id, v_review_id,
            'Reply to my own comment', v_parent_id) INTO v_returned_id;
        IF EXISTS (
            SELECT 1 FROM public.comment WHERE id = v_returned_id
                AND member_id = v_commenter_id AND parent_comment_id = v_parent_id
        ) THEN
            RAISE NOTICE 'PASS: non-review author replied to own comment';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: non-review author reply to own comment';
            v_failed := v_failed + 1;
        END IF;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: non-review author reply to own comment: %', SQLERRM;
        v_failed := v_failed + 1;
    END;

    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_member FROM public.member;
    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_review FROM public.review;
    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_parent FROM public.comment;

    -- An unexpected successful call is rolled back by the P0002 exception.
    -- Every case also checks that fixture rows remain unchanged.
    FOR v_test IN
        SELECT * FROM (VALUES
            ('invalid member ID', v_bad_member, v_review_id, 'Valid comment'::TEXT,
                NULL::INTEGER, 'Your account could not be found. Please log in again.'),
            ('NULL member ID', NULL::INTEGER, v_review_id, 'Valid comment'::TEXT,
                NULL::INTEGER, 'Your account could not be found. Please log in again.'),
            ('nonexistent review ID', v_commenter_id, v_bad_review, 'Valid comment'::TEXT,
                NULL::INTEGER, 'The selected review does not exist.'),
            ('NULL review ID', v_commenter_id, NULL::INTEGER, 'Valid comment'::TEXT,
                NULL::INTEGER, 'Please select a review to comment on.'),
            ('review author top-level comment', v_author_id, v_review_id,
                'Valid comment'::TEXT, NULL::INTEGER,
                'You cannot post a top-level comment on your own review.'),
            ('review author reply to own comment', v_author_id, v_review_id,
                'Valid comment'::TEXT, v_author_reply_id,
                'You can only reply to other members'' comments on your own review.'),
            ('nonexistent parent comment ID', v_commenter_id, v_review_id,
                'Valid comment'::TEXT, v_bad_parent,
                'The comment you are replying to does not exist.'),
            ('parent from another review', v_commenter_id, v_review_id,
                'Valid comment'::TEXT, v_other_parent_id,
                'You can only reply to comments on the same review.'),
            ('soft-deleted parent', v_commenter_id, v_review_id,
                'Valid comment'::TEXT, v_deleted_parent_id,
                'You cannot reply to a deleted comment.'),
            ('NULL comment text', v_commenter_id, v_review_id, NULL::TEXT,
                NULL::INTEGER, 'Please enter a comment.'),
            ('empty comment text', v_commenter_id, v_review_id, ''::TEXT,
                NULL::INTEGER, 'Please enter a comment.'),
            ('space-only comment text', v_commenter_id, v_review_id, '   '::TEXT,
                NULL::INTEGER, 'Please enter a comment.'),
            ('tab-only comment text', v_commenter_id, v_review_id, E'\t'::TEXT,
                NULL::INTEGER, 'Please enter a comment.'),
            ('newline-only comment text', v_commenter_id, v_review_id, E'\n'::TEXT,
                NULL::INTEGER, 'Please enter a comment.'),
            ('mixed whitespace comment text', v_commenter_id, v_review_id, E' \t\n '::TEXT,
                NULL::INTEGER, 'Please enter a comment.')
        ) AS tests(name, member_id, review_id, comment_text, parent_id, expected_message)
    LOOP
        SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY r.id), '[]'::JSONB)
        INTO v_reviews_before FROM public.review AS r
        WHERE r.id IN (v_review_id, v_other_review_id);
        SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
        INTO v_comments_before FROM public.comment AS c
        WHERE c.review_id IN (v_review_id, v_other_review_id);

        BEGIN
            PERFORM public.create_comment(v_test.member_id, v_test.review_id,
                v_test.comment_text, v_test.parent_id);
            RAISE EXCEPTION 'create_comment unexpectedly accepted %', v_test.name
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
            RAISE NOTICE 'PASS: % left reviews and comments unchanged', v_test.name;
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: % changed a review or comment', v_test.name;
            v_failed := v_failed + 1;
        END IF;
    END LOOP;

    SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY r.id), '[]'::JSONB)
    INTO v_reviews_after FROM public.review AS r
    WHERE r.id IN (v_review_id, v_other_review_id);
    SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id), '[]'::JSONB)
    INTO v_existing_comments_after FROM public.comment AS c
    WHERE c.id IN (v_parent_id, v_author_reply_id, v_existing_reply_id,
        v_deleted_parent_id, v_other_parent_id);
    IF v_reviews_after = v_reviews_original
        AND v_existing_comments_after = v_existing_comments THEN
        RAISE NOTICE 'PASS: original reviews, comments and replies unchanged';
        v_passed := v_passed + 1;
    ELSE
        RAISE NOTICE 'FAIL: original review or comment fixture changed';
        v_failed := v_failed + 1;
    END IF;

    RAISE NOTICE 'CREATE_COMMENT TEST SUMMARY: % passed, % failed', v_passed, v_failed;
END;
$$;

ROLLBACK;
