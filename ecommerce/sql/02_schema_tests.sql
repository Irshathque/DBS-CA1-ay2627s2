-- ============================================
-- REVIEW AND COMMENT SCHEMA TESTS
-- ============================================
-- These tests cover schema constraints only. Completed-purchase eligibility,

BEGIN;

DO $$
DECLARE
    v_review_one INTEGER;
    v_review_two INTEGER;
    v_parent INTEGER;
    v_reply INTEGER;
    v_nested INTEGER;
    v_other_comment INTEGER;
    v_physical_parent INTEGER;
    v_physical_reply INTEGER;
    v_physical_nested INTEGER;
    v_review_comment INTEGER;
    v_review_reply INTEGER;
    v_bad_member INTEGER;
    v_bad_product INTEGER;
    v_bad_review INTEGER;
    v_bad_parent INTEGER;
    v_self_id INTEGER;
    v_test RECORD;
    v_error_state TEXT;
    v_error_constraint TEXT;
    v_error_column TEXT;
    v_passed INTEGER := 0;
    v_failed INTEGER := 0;
BEGIN
    -- Known members/products are used only as FK targets; seed rows are never changed.
    -- Stop if the two test member/product pairs already have reviews. This prevents
    -- the later deletion tests from touching any pre-existing review.
    IF EXISTS (SELECT 1 FROM public.review WHERE member_id = 2 AND product_id = 1)
        OR EXISTS (SELECT 1 FROM public.review WHERE member_id = 3 AND product_id = 2) THEN
        RAISE EXCEPTION 'Test review pairs (2,1) and (3,2) must not already exist';
    END IF;

    -- Choose absent IDs without assuming any SERIAL sequence value.
    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_member FROM public.member;
    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_product FROM public.product;
    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_review FROM public.review;
    SELECT COALESCE(MIN(id), 0) - 1 INTO v_bad_parent FROM public.comment;
    v_self_id := v_bad_parent - 1;

    -- Valid review insertions also provide two distinct review IDs for comment tests.
    BEGIN
        INSERT INTO public.review (member_id, product_id, rating, review_text)
        VALUES (2, 1, 5, 'Schema test review one') RETURNING id INTO v_review_one;
        RAISE NOTICE 'PASS: valid review insertion (id=%)', v_review_one;
        v_passed := v_passed + 1;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: valid review insertion: %', SQLERRM;
        v_failed := v_failed + 1;
    END;

    BEGIN
        INSERT INTO public.review (member_id, product_id, rating, review_text)
        VALUES (3, 2, 4, 'Schema test review two') RETURNING id INTO v_review_two;
        RAISE NOTICE 'PASS: second review for separate discussion (id=%)', v_review_two;
        v_passed := v_passed + 1;
    EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'FAIL: second review for separate discussion: %', SQLERRM;
        v_failed := v_failed + 1;
    END;

    IF v_review_one IS NULL OR v_review_two IS NULL THEN
        RAISE NOTICE 'FAIL: review fixtures unavailable; skipping dependent tests';
        v_failed := v_failed + 1;
    ELSE
        -- Each statement runs in its own exception block (a PL/pgSQL
        -- subtransaction). Match both SQLSTATE and the named constraint/column.
        FOR v_test IN
            SELECT * FROM (VALUES
                ('rating below 1', format('INSERT INTO public.review (member_id, product_id, rating, review_text) VALUES (4, 1, 0, %L)', 'Test'), '23514', 'ck_review_rating'),
                ('rating above 5', format('INSERT INTO public.review (member_id, product_id, rating, review_text) VALUES (4, 1, 6, %L)', 'Test'), '23514', 'ck_review_rating'),
                ('NULL rating', 'INSERT INTO public.review (member_id, product_id, rating, review_text) VALUES (4, 1, NULL, ''Test'')', '23502', 'rating'),
                ('NULL review text', 'INSERT INTO public.review (member_id, product_id, rating, review_text) VALUES (4, 1, 3, NULL)', '23502', 'review_text'),
                ('empty review text', 'INSERT INTO public.review (member_id, product_id, rating, review_text) VALUES (4, 1, 3, '''')', '23514', 'ck_review_text_not_blank'),
                ('space-only review text', 'INSERT INTO public.review (member_id, product_id, rating, review_text) VALUES (4, 1, 3, ''   '')', '23514', 'ck_review_text_not_blank'),
                ('duplicate member/product review', 'INSERT INTO public.review (member_id, product_id, rating, review_text) VALUES (2, 1, 3, ''Duplicate'')', '23505', 'uq_review_member_product'),
                ('invalid review member FK', format('INSERT INTO public.review (member_id, product_id, rating, review_text) VALUES (%s, 1, 3, ''Test'')', v_bad_member), '23503', 'fk_review_member'),
                ('invalid review product FK', format('INSERT INTO public.review (member_id, product_id, rating, review_text) VALUES (4, %s, 3, ''Test'')', v_bad_product), '23503', 'fk_review_product')
            ) AS tests(name, statement, expected_state, expected_constraint)
        LOOP
            BEGIN
                EXECUTE v_test.statement;
                RAISE NOTICE 'FAIL: % accepted invalid row', v_test.name;
                v_failed := v_failed + 1;
            EXCEPTION WHEN OTHERS THEN
                GET STACKED DIAGNOSTICS v_error_state = RETURNED_SQLSTATE,
                    v_error_constraint = CONSTRAINT_NAME,
                    v_error_column = COLUMN_NAME;
                IF v_error_state = v_test.expected_state
                    AND (v_error_constraint = v_test.expected_constraint
                        OR (v_error_state = '23502'
                            AND v_error_column = v_test.expected_constraint)) THEN
                    RAISE NOTICE 'PASS: % (% / %)', v_test.name, v_error_state,
                        v_test.expected_constraint;
                    v_passed := v_passed + 1;
                ELSE
                    RAISE NOTICE 'FAIL: %: expected % / %, got % / % (column %)', v_test.name,
                        v_test.expected_state, v_test.expected_constraint,
                        v_error_state, v_error_constraint, v_error_column;
                    v_failed := v_failed + 1;
                END IF;
            END;
        END LOOP;

        -- Build an actual three-level tree and a comment on the other review.
        INSERT INTO public.comment (review_id, member_id, comment_text)
        VALUES (v_review_one, 3, 'Top-level comment') RETURNING id INTO v_parent;
        RAISE NOTICE 'PASS: valid top-level comment (id=%)', v_parent;
        v_passed := v_passed + 1;

        INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
        VALUES (v_review_one, 4, v_parent, 'Reply') RETURNING id INTO v_reply;
        RAISE NOTICE 'PASS: valid reply (id=%)', v_reply;
        v_passed := v_passed + 1;

        INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
        VALUES (v_review_one, 5, v_reply, 'Nested reply') RETURNING id INTO v_nested;
        RAISE NOTICE 'PASS: valid multi-level nested reply (id=%)', v_nested;
        v_passed := v_passed + 1;

        INSERT INTO public.comment (review_id, member_id, comment_text)
        VALUES (v_review_two, 2, 'Other review comment') RETURNING id INTO v_other_comment;

        FOR v_test IN
            SELECT * FROM (VALUES
                ('invalid comment review FK', format('INSERT INTO public.comment (review_id, member_id, comment_text) VALUES (%s, 4, ''Test'')', v_bad_review), '23503', 'fk_comment_review'),
                ('invalid comment member FK', format('INSERT INTO public.comment (review_id, member_id, comment_text) VALUES (%s, %s, ''Test'')', v_review_one, v_bad_member), '23503', 'fk_comment_member'),
                ('invalid parent comment FK', format('INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text) VALUES (%s, 4, %s, ''Test'')', v_review_one, v_bad_parent), '23503', 'fk_comment_parent_review'),
                ('parent belonging to another review', format('INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text) VALUES (%s, 4, %s, ''Test'')', v_review_one, v_other_comment), '23503', 'fk_comment_parent_review'),
                ('self-referencing comment', format('INSERT INTO public.comment (id, review_id, member_id, parent_comment_id, comment_text) VALUES (%s, %s, 4, %s, ''Test'')', v_self_id, v_review_one, v_self_id), '23514', 'ck_comment_parent_not_self'),
                ('active comment with NULL text', format('INSERT INTO public.comment (review_id, member_id, comment_text) VALUES (%s, 4, NULL)', v_review_one), '23514', 'ck_comment_text_state'),
                ('active comment with empty text', format('INSERT INTO public.comment (review_id, member_id, comment_text) VALUES (%s, 4, '''')', v_review_one), '23514', 'ck_comment_text_state'),
                ('active comment with space-only text', format('INSERT INTO public.comment (review_id, member_id, comment_text) VALUES (%s, 4, ''   '')', v_review_one), '23514', 'ck_comment_text_state'),
                ('active comment with deletion timestamp', format('INSERT INTO public.comment (review_id, member_id, comment_text, deleted_at) VALUES (%s, 4, ''Test'', now())', v_review_one), '23514', 'ck_comment_text_state'),
                ('deleted comment retaining text', format('INSERT INTO public.comment (review_id, member_id, comment_text, is_deleted, deleted_at) VALUES (%s, 4, ''Original'', TRUE, now())', v_review_one), '23514', 'ck_comment_text_state'),
                ('deleted comment without timestamp', format('INSERT INTO public.comment (review_id, member_id, comment_text, is_deleted) VALUES (%s, 4, NULL, TRUE)', v_review_one), '23514', 'ck_comment_text_state')
            ) AS tests(name, statement, expected_state, expected_constraint)
        LOOP
            BEGIN
                EXECUTE v_test.statement;
                RAISE NOTICE 'FAIL: % accepted invalid row', v_test.name;
                v_failed := v_failed + 1;
            EXCEPTION WHEN OTHERS THEN
                GET STACKED DIAGNOSTICS v_error_state = RETURNED_SQLSTATE,
                    v_error_constraint = CONSTRAINT_NAME,
                    v_error_column = COLUMN_NAME;
                IF v_error_state = v_test.expected_state
                    AND v_error_constraint = v_test.expected_constraint THEN
                    RAISE NOTICE 'PASS: % (% / %)', v_test.name, v_error_state, v_error_constraint;
                    v_passed := v_passed + 1;
                ELSE
                    RAISE NOTICE 'FAIL: %: expected % / %, got % / %', v_test.name,
                        v_test.expected_state, v_test.expected_constraint,
                        v_error_state, v_error_constraint;
                    v_failed := v_failed + 1;
                END IF;
            END;
        END LOOP;

        BEGIN
            INSERT INTO public.comment (review_id, member_id, comment_text, is_deleted, deleted_at)
            VALUES (v_review_one, 4, NULL, TRUE, now());
            RAISE NOTICE 'PASS: valid deleted comment state';
            v_passed := v_passed + 1;
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'FAIL: valid deleted comment state: %', SQLERRM;
            v_failed := v_failed + 1;
        END;

        -- Soft deletion is an UPDATE: parent and all existing links remain.
        UPDATE public.comment SET is_deleted = TRUE, comment_text = NULL, deleted_at = now()
        WHERE id = v_parent;
        IF EXISTS (SELECT 1 FROM public.comment WHERE id = v_parent
            AND is_deleted = TRUE AND comment_text IS NULL AND deleted_at IS NOT NULL) THEN
            RAISE NOTICE 'PASS: soft-deleted parent has no original text';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: soft-deleted parent state';
            v_failed := v_failed + 1;
        END IF;

        IF EXISTS (SELECT 1 FROM public.comment WHERE id = v_reply AND parent_comment_id = v_parent)
            AND EXISTS (SELECT 1 FROM public.comment WHERE id = v_nested AND parent_comment_id = v_reply) THEN
            RAISE NOTICE 'PASS: replies and nested replies remain linked after soft deletion';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: reply links after soft deletion';
            v_failed := v_failed + 1;
        END IF;

        -- Separate tree for physical-parent behavior. Never delete a seeded row.
        INSERT INTO public.comment (review_id, member_id, comment_text)
        VALUES (v_review_one, 3, 'Physical parent') RETURNING id INTO v_physical_parent;
        INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
        VALUES (v_review_one, 4, v_physical_parent, 'Physical reply') RETURNING id INTO v_physical_reply;
        INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
        VALUES (v_review_one, 5, v_physical_reply, 'Physical nested reply') RETURNING id INTO v_physical_nested;
        DELETE FROM public.comment WHERE id = v_physical_parent;
        IF NOT EXISTS (SELECT 1 FROM public.comment WHERE id = v_physical_parent)
            AND EXISTS (SELECT 1 FROM public.comment WHERE id = v_physical_reply
                AND parent_comment_id IS NULL AND review_id = v_review_one)
            AND EXISTS (SELECT 1 FROM public.comment WHERE id = v_physical_nested
                AND parent_comment_id = v_physical_reply) THEN
            RAISE NOTICE 'PASS: physical parent deletion preserves and detaches direct reply';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: physical parent deletion behavior';
            v_failed := v_failed + 1;
        END IF;

        -- Separate review tree to prove review deletion cascades at every depth.
        INSERT INTO public.comment (review_id, member_id, comment_text)
        VALUES (v_review_one, 4, 'Review cascade parent') RETURNING id INTO v_review_comment;
        INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
        VALUES (v_review_one, 5, v_review_comment, 'Review cascade reply') RETURNING id INTO v_review_reply;
        DELETE FROM public.review WHERE id = v_review_one;
        IF NOT EXISTS (SELECT 1 FROM public.review WHERE id = v_review_one)
            AND NOT EXISTS (SELECT 1 FROM public.comment WHERE review_id = v_review_one)
            AND NOT EXISTS (SELECT 1 FROM public.comment WHERE id IN
                (v_parent, v_reply, v_nested, v_physical_reply, v_physical_nested,
                 v_review_comment, v_review_reply)) THEN
            RAISE NOTICE 'PASS: deleting a review permanently removes all its comments and replies';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: review deletion cascade';
            v_failed := v_failed + 1;
        END IF;

        IF EXISTS (SELECT 1 FROM public.review WHERE id = v_review_two)
            AND EXISTS (SELECT 1 FROM public.comment WHERE id = v_other_comment
                AND review_id = v_review_two) THEN
            RAISE NOTICE 'PASS: other review and its comment remain unaffected';
            v_passed := v_passed + 1;
        ELSE
            RAISE NOTICE 'FAIL: other review was affected';
            v_failed := v_failed + 1;
        END IF;
    END IF;

    RAISE NOTICE 'SCHEMA TEST SUMMARY: % passed, % failed', v_passed, v_failed;
    RAISE NOTICE 'Business rules requiring future routines were not tested.';
END;
$$ LANGUAGE PLPGSQL;

ROLLBACK;
