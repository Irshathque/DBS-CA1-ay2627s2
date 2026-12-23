SELECT r.id AS review_id, r.member_id AS review_member_id, r.product_id,
    r.review_text, c.id AS comment_id, c.member_id AS comment_member_id,
    c.parent_comment_id, c.comment_text, c.is_deleted
FROM public.review AS r
LEFT JOIN public.comment AS c ON c.review_id = r.id
WHERE (r.member_id = 3 AND r.product_id = 7)
    OR (r.member_id = 5 AND r.product_id = 6)
ORDER BY r.id, c.id;

-- CONFIRMED CLEANUP
BEGIN;

DO $$
DECLARE
    v_janet_review_id INTEGER;
    v_sarah_review_id INTEGER;
    v_janet_text TEXT;
    v_sarah_text TEXT;
    v_deleted_count INTEGER;
BEGIN
    -- Lock reviews before comments, matching create_comment's lock order.
    SELECT r.id, r.review_text INTO v_janet_review_id, v_janet_text
    FROM public.review AS r
    WHERE r.member_id = 3 AND r.product_id = 7
    FOR UPDATE;
    SELECT r.id, r.review_text INTO v_sarah_review_id, v_sarah_text
    FROM public.review AS r
    WHERE r.member_id = 5 AND r.product_id = 6
    FOR UPDATE;

    IF (v_janet_review_id IS NOT NULL AND
            v_janet_text <> 'Postman CA1 create-comment Janet product 7 v1')
        OR (v_sarah_review_id IS NOT NULL AND
            v_sarah_text <> 'Postman CA1 create-comment Sarah product 6 v1') THEN
        RAISE EXCEPTION 'Fixture conflict: a review does not have the exact test marker.';
    END IF;

    PERFORM 1 FROM public.comment AS c
    WHERE c.review_id IN (v_janet_review_id, v_sarah_review_id)
    FOR UPDATE;

    IF EXISTS (
        SELECT 1
        FROM public.comment AS c
        LEFT JOIN public.comment AS p ON p.id = c.parent_comment_id
        WHERE c.review_id IN (v_janet_review_id, v_sarah_review_id)
            AND (
                c.is_deleted = FALSE AND c.deleted_at IS NULL AND (
                    (c.review_id = v_janet_review_id AND c.member_id = 4
                        AND c.parent_comment_id IS NULL
                        AND c.comment_text IN (
                            'Postman CA1 create-comment Mike top omitted v1',
                            'Postman CA1 create-comment Mike top null v1'))
                    OR (c.review_id = v_janet_review_id AND c.member_id = 5
                        AND c.comment_text = 'Postman CA1 create-comment Sarah reply v1'
                        AND p.review_id = v_janet_review_id AND p.member_id = 4
                        AND p.comment_text = 'Postman CA1 create-comment Mike top omitted v1')
                    OR (c.review_id = v_janet_review_id AND c.member_id = 3
                        AND c.comment_text = 'Postman CA1 create-comment Janet reply v1'
                        AND p.review_id = v_janet_review_id AND p.member_id = 4
                        AND p.comment_text = 'Postman CA1 create-comment Mike top omitted v1')
                    OR (c.review_id = v_janet_review_id AND c.member_id = 4
                        AND c.comment_text = 'Postman CA1 create-comment Mike nested v1'
                        AND p.review_id = v_janet_review_id AND p.member_id = 3
                        AND p.comment_text = 'Postman CA1 create-comment Janet reply v1')
                    OR (c.review_id = v_janet_review_id AND c.member_id = 4
                        AND c.comment_text = 'Postman CA1 create-comment Mike own reply v1'
                        AND p.review_id = v_janet_review_id AND p.member_id = 4
                        AND p.comment_text = 'Postman CA1 create-comment Mike top omitted v1')
                    OR (c.review_id = v_sarah_review_id AND c.member_id = 3
                        AND c.parent_comment_id IS NULL
                        AND c.comment_text = 'Postman CA1 create-comment Janet other review v1')
                )
            ) IS NOT TRUE
    ) OR EXISTS (
        SELECT 1 FROM public.comment AS c
        WHERE c.review_id IN (v_janet_review_id, v_sarah_review_id)
        GROUP BY c.comment_text HAVING COUNT(*) > 1
    ) THEN
        RAISE EXCEPTION 'Fixture conflict: unexpected or duplicate comments. Nothing deleted.';
    END IF;

    DELETE FROM public.review AS r
    WHERE (r.id = v_janet_review_id AND r.member_id = 3 AND r.product_id = 7
            AND r.review_text = 'Postman CA1 create-comment Janet product 7 v1')
        OR (r.id = v_sarah_review_id AND r.member_id = 5 AND r.product_id = 6
            AND r.review_text = 'Postman CA1 create-comment Sarah product 6 v1');
    GET DIAGNOSTICS v_deleted_count = ROW_COUNT;
    RAISE NOTICE 'Deleted % marked Postman review fixture(s) and their comments.',
        v_deleted_count;
END;
$$;

COMMIT;
