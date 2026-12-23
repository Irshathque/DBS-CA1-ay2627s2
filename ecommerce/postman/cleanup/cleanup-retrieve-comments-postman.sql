-- Preview Janet's three marked review pairs and all associated comments.
SELECT r.id AS review_id, r.member_id AS review_member_id, r.product_id,
    r.review_text, c.id AS comment_id, c.member_id AS comment_member_id,
    c.parent_comment_id, c.comment_text, c.is_deleted, c.deleted_at
FROM public.review AS r
LEFT JOIN public.comment AS c ON c.review_id = r.id
WHERE r.member_id = 3 AND r.product_id IN (8, 11, 5)
ORDER BY r.id, c.id;

-- CONFIRMED CLEANUP
BEGIN;

DO $$
DECLARE
    v_main_review_id INTEGER;
    v_other_review_id INTEGER;
    v_empty_review_id INTEGER;
    v_deleted_count INTEGER;
BEGIN
    -- Lock reviews before comments, matching create_comment's lock order.
    SELECT r.id INTO v_main_review_id
    FROM public.review AS r
    WHERE r.member_id = 3 AND r.product_id = 8
        AND r.review_text = 'Postman CA1 retrieve-comments Janet product 8 v1'
    FOR UPDATE;
    SELECT r.id INTO v_other_review_id
    FROM public.review AS r
    WHERE r.member_id = 3 AND r.product_id = 11
        AND r.review_text = 'Postman CA1 retrieve-comments Janet product 11 v1'
    FOR UPDATE;
    SELECT r.id INTO v_empty_review_id
    FROM public.review AS r
    WHERE r.member_id = 3 AND r.product_id = 5
        AND r.review_text = 'Postman CA1 retrieve-comments Janet product 5 empty v1'
    FOR UPDATE;

    IF EXISTS (
        SELECT 1 FROM public.review AS r
        WHERE r.member_id = 3 AND (
            (r.product_id = 8 AND r.review_text IS DISTINCT FROM
                'Postman CA1 retrieve-comments Janet product 8 v1')
            OR (r.product_id = 11 AND r.review_text IS DISTINCT FROM
                'Postman CA1 retrieve-comments Janet product 11 v1')
            OR (r.product_id = 5 AND r.review_text IS DISTINCT FROM
                'Postman CA1 retrieve-comments Janet product 5 empty v1')
        )
    ) THEN
        RAISE EXCEPTION 'Fixture conflict: review marker or owner differs. Nothing deleted.';
    END IF;

    PERFORM 1 FROM public.comment AS c
    WHERE c.review_id IN (v_main_review_id, v_other_review_id, v_empty_review_id)
    ORDER BY c.id FOR UPDATE;

    IF EXISTS (
        WITH expected (review_id, member_id, comment_text, parent_text) AS (
            VALUES
                (v_main_review_id, 4, 'Postman CA1 retrieve-comments Mike top v1', NULL),
                (v_main_review_id, 3, 'Postman CA1 retrieve-comments Janet reply v1',
                    'Postman CA1 retrieve-comments Mike top v1'),
                (v_main_review_id, 5, 'Postman CA1 retrieve-comments Sarah nested v1',
                    'Postman CA1 retrieve-comments Janet reply v1'),
                (v_main_review_id, 4, 'Postman CA1 retrieve-comments Mike own reply v1',
                    'Postman CA1 retrieve-comments Mike top v1'),
                (v_other_review_id, 5, 'Postman CA1 retrieve-comments Sarah other review v1', NULL)
        )
        SELECT 1
        FROM public.comment AS c
        LEFT JOIN public.comment AS p ON p.id = c.parent_comment_id
        WHERE c.review_id IN (v_main_review_id, v_other_review_id, v_empty_review_id)
            AND (c.is_deleted IS DISTINCT FROM FALSE OR c.deleted_at IS NOT NULL
                OR NOT EXISTS (
                    SELECT 1 FROM expected AS e
                    WHERE e.review_id = c.review_id AND e.member_id = c.member_id
                        AND e.comment_text = c.comment_text
                        AND ((e.parent_text IS NULL AND c.parent_comment_id IS NULL)
                            OR (e.parent_text IS NOT NULL AND p.review_id = c.review_id
                                AND p.comment_text = e.parent_text))
                ))
    ) OR EXISTS (
        SELECT 1 FROM public.comment AS c
        WHERE c.review_id IN (v_main_review_id, v_other_review_id, v_empty_review_id)
        GROUP BY c.review_id, c.comment_text HAVING COUNT(*) > 1
    ) THEN
        RAISE EXCEPTION 'Fixture conflict: unexpected or changed comments. Nothing deleted.';
    END IF;

    DELETE FROM public.review AS r
    WHERE (r.id = v_main_review_id AND r.member_id = 3 AND r.product_id = 8
            AND r.review_text = 'Postman CA1 retrieve-comments Janet product 8 v1')
        OR (r.id = v_other_review_id AND r.member_id = 3 AND r.product_id = 11
            AND r.review_text = 'Postman CA1 retrieve-comments Janet product 11 v1')
        OR (r.id = v_empty_review_id AND r.member_id = 3 AND r.product_id = 5
            AND r.review_text = 'Postman CA1 retrieve-comments Janet product 5 empty v1');
    GET DIAGNOSTICS v_deleted_count = ROW_COUNT;
    RAISE NOTICE 'Deleted % marked Postman review fixture(s) and their comments.',
        v_deleted_count;
END;
$$;

COMMIT;
