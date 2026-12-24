SELECT r.id AS review_id, r.member_id AS review_member_id, r.product_id,
    r.review_text, c.id AS comment_id, c.member_id AS comment_member_id,
    c.parent_comment_id, c.comment_text, c.is_deleted, c.deleted_at
FROM public.review AS r
LEFT JOIN public.comment AS c ON c.review_id = r.id
WHERE (r.member_id = 7 AND r.product_id IN (9, 10))
    OR (r.member_id = 8 AND r.product_id = 10)
ORDER BY r.id, c.id;

-- CONFIRMED CLEANUP
BEGIN;

DO $$
DECLARE
    v_emily_main_id INTEGER;
    v_ryan_main_id INTEGER;
    v_emily_other_id INTEGER;
    v_deleted_count INTEGER;
BEGIN
    -- Lock each candidate review before checking its marker and comments.
    SELECT r.id INTO v_emily_main_id
    FROM public.review AS r
    WHERE r.member_id = 7 AND r.product_id = 10
    FOR UPDATE;

    SELECT r.id INTO v_ryan_main_id
    FROM public.review AS r
    WHERE r.member_id = 8 AND r.product_id = 10
    FOR UPDATE;

    SELECT r.id INTO v_emily_other_id
    FROM public.review AS r
    WHERE r.member_id = 7 AND r.product_id = 9
    FOR UPDATE;

    IF EXISTS (
        SELECT 1 FROM public.review AS r
        WHERE (r.member_id = 7 AND r.product_id = 10
                AND r.review_text IS DISTINCT FROM
                    'Postman CA1 retrieve-product-reviews Emily product 10 v1')
            OR (r.member_id = 8 AND r.product_id = 10
                AND r.review_text IS DISTINCT FROM
                    'Postman CA1 retrieve-product-reviews Ryan product 10 v1')
            OR (r.member_id = 7 AND r.product_id = 9
                AND r.review_text IS DISTINCT FROM
                    'Postman CA1 retrieve-product-reviews Emily product 9 v1')
    ) THEN
        RAISE EXCEPTION 'Fixture conflict: review marker or owner differs. Nothing deleted.';
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.comment AS c
        WHERE c.review_id IN (v_emily_main_id, v_ryan_main_id, v_emily_other_id)
    ) THEN
        RAISE EXCEPTION 'Fixture conflict: a marked review has comments. Nothing deleted.';
    END IF;

    -- Each pair is unique; interrupted test runs may leave only some fixtures.
    DELETE FROM public.review AS r
    WHERE (r.id = v_emily_main_id AND r.member_id = 7 AND r.product_id = 10
            AND r.review_text = 'Postman CA1 retrieve-product-reviews Emily product 10 v1')
        OR (r.id = v_ryan_main_id AND r.member_id = 8 AND r.product_id = 10
            AND r.review_text = 'Postman CA1 retrieve-product-reviews Ryan product 10 v1')
        OR (r.id = v_emily_other_id AND r.member_id = 7 AND r.product_id = 9
            AND r.review_text = 'Postman CA1 retrieve-product-reviews Emily product 9 v1');

    GET DIAGNOSTICS v_deleted_count = ROW_COUNT;
    IF v_deleted_count <> (
        (v_emily_main_id IS NOT NULL)::INTEGER +
        (v_ryan_main_id IS NOT NULL)::INTEGER +
        (v_emily_other_id IS NOT NULL)::INTEGER
    ) THEN
        RAISE EXCEPTION 'Fixture conflict: review count changed. Nothing deleted.';
    END IF;

    RAISE NOTICE 'Deleted % Retrieve Product Reviews fixture review(s).', v_deleted_count;
END;
$$;

COMMIT;
