-- Preview the marked John product 11 review and every associated comment.
SELECT r.id AS review_id, r.member_id AS review_member_id, r.product_id,
    r.review_text, c.id AS comment_id, c.member_id AS comment_member_id,
    c.parent_comment_id, c.comment_text, c.is_deleted, c.deleted_at
FROM public.review AS r
LEFT JOIN public.comment AS c ON c.review_id = r.id
WHERE r.member_id = 2 AND r.product_id = 11
ORDER BY r.id, c.id;

-- CONFIRMED CLEANUP
BEGIN;

DO $$
DECLARE
    v_review_id INTEGER;
    v_review_text TEXT;
    v_review_created_at TIMESTAMP WITHOUT TIME ZONE;
    v_top_id INTEGER;
    v_reply_id INTEGER;
    v_nested_id INTEGER;
    v_other_id INTEGER;
    v_child_id INTEGER;
    v_deleted_count INTEGER;
BEGIN
    -- Lock the review before its comments, matching the function lock order.
    SELECT r.id, r.review_text, r.created_at
    INTO v_review_id, v_review_text, v_review_created_at
    FROM public.review AS r
    WHERE r.member_id = 2 AND r.product_id = 11
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE NOTICE 'No Delete Comment review fixture exists. Nothing deleted.';
        RETURN;
    END IF;

    IF v_review_text IS DISTINCT FROM
        'Postman CA1 delete-comment John product 11 v1' THEN
        RAISE EXCEPTION 'Fixture conflict: review marker or owner differs. Nothing deleted.';
    END IF;

    PERFORM 1 FROM public.comment AS c
    WHERE c.review_id = v_review_id
    ORDER BY c.id FOR UPDATE;

    -- A deleted comment has no text. Identify it using its author and its
    -- exact position in this marked discussion; reject extra matching rows.
    SELECT c.id INTO v_top_id
    FROM public.comment AS c
    WHERE c.review_id = v_review_id AND c.member_id = 4
        AND c.parent_comment_id IS NULL
        AND ((c.is_deleted = FALSE AND c.deleted_at IS NULL
                AND c.comment_text = 'Postman CA1 delete-comment Mike top v1')
            OR (c.is_deleted = TRUE AND c.comment_text IS NULL
                AND c.deleted_at IS NOT NULL AND c.deleted_at >= c.created_at))
    ORDER BY c.id LIMIT 1;

    SELECT c.id INTO v_reply_id
    FROM public.comment AS c
    WHERE c.review_id = v_review_id AND c.member_id = 3
        AND c.parent_comment_id = v_top_id
        AND ((c.is_deleted = FALSE AND c.deleted_at IS NULL
                AND c.comment_text = 'Postman CA1 delete-comment Janet reply v1')
            OR (c.is_deleted = TRUE AND c.comment_text IS NULL
                AND c.deleted_at IS NOT NULL AND c.deleted_at >= c.created_at))
    ORDER BY c.id LIMIT 1;

    SELECT c.id INTO v_nested_id
    FROM public.comment AS c
    WHERE c.review_id = v_review_id AND c.member_id = 5
        AND c.parent_comment_id = v_reply_id AND c.is_deleted = FALSE
        AND c.deleted_at IS NULL
        AND c.comment_text = 'Postman CA1 delete-comment Sarah nested v1'
    ORDER BY c.id LIMIT 1;

    SELECT c.id INTO v_other_id
    FROM public.comment AS c
    WHERE c.review_id = v_review_id AND c.member_id = 5
        AND c.parent_comment_id IS NULL AND c.is_deleted = FALSE
        AND c.deleted_at IS NULL
        AND c.comment_text = 'Postman CA1 delete-comment Sarah other v1'
    ORDER BY c.id LIMIT 1;

    SELECT c.id INTO v_child_id
    FROM public.comment AS c
    WHERE c.review_id = v_review_id AND c.member_id = 2
        AND c.parent_comment_id = v_reply_id AND c.is_deleted = FALSE
        AND c.deleted_at IS NULL
        AND c.comment_text = 'Postman CA1 delete-comment John descendant v1'
    ORDER BY c.id LIMIT 1;

    IF EXISTS (
        SELECT 1 FROM public.comment AS c
        WHERE c.review_id = v_review_id AND
            (c.created_at < v_review_created_at OR (
                (c.id = v_top_id AND c.member_id = 4
                    AND c.parent_comment_id IS NULL AND
                    ((c.is_deleted = FALSE AND c.deleted_at IS NULL
                        AND c.comment_text = 'Postman CA1 delete-comment Mike top v1')
                    OR (c.is_deleted = TRUE AND c.comment_text IS NULL
                        AND c.deleted_at IS NOT NULL AND c.deleted_at >= c.created_at)))
                OR (c.id = v_reply_id AND c.member_id = 3
                    AND c.parent_comment_id = v_top_id AND
                    ((c.is_deleted = FALSE AND c.deleted_at IS NULL
                        AND c.comment_text = 'Postman CA1 delete-comment Janet reply v1')
                    OR (c.is_deleted = TRUE AND c.comment_text IS NULL
                        AND c.deleted_at IS NOT NULL AND c.deleted_at >= c.created_at)))
                OR (c.id = v_nested_id AND c.member_id = 5
                    AND c.parent_comment_id = v_reply_id AND c.is_deleted = FALSE
                    AND c.deleted_at IS NULL
                    AND c.comment_text = 'Postman CA1 delete-comment Sarah nested v1')
                OR (c.id = v_other_id AND c.member_id = 5
                    AND c.parent_comment_id IS NULL AND c.is_deleted = FALSE
                    AND c.deleted_at IS NULL
                    AND c.comment_text = 'Postman CA1 delete-comment Sarah other v1')
                OR (c.id = v_child_id AND c.member_id = 2
                    AND c.parent_comment_id = v_reply_id AND c.is_deleted = FALSE
                    AND c.deleted_at IS NULL
                    AND c.comment_text = 'Postman CA1 delete-comment John descendant v1')
            ) IS NOT TRUE)
    ) THEN
        RAISE EXCEPTION 'Fixture conflict: unexpected or changed comment. Nothing deleted.';
    END IF;

    DELETE FROM public.review AS r
    WHERE r.id = v_review_id AND r.member_id = 2 AND r.product_id = 11
        AND r.review_text = 'Postman CA1 delete-comment John product 11 v1';
    GET DIAGNOSTICS v_deleted_count = ROW_COUNT;
    RAISE NOTICE 'Deleted % marked Delete Comment review fixture(s) and their comments.',
        v_deleted_count;
END;
$$;

COMMIT;
