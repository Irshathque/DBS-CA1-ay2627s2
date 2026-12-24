-- ============================================
-- REVIEW FUNCTIONS
-- ============================================

-- Creates one review for a product the member has bought in a completed order.
-- The UNIQUE constraint also protects against concurrent duplicate requests.
CREATE OR REPLACE FUNCTION public.create_review (
    p_member_id INTEGER,
    p_product_id INTEGER,
    p_rating NUMERIC,
    p_review_text TEXT
) RETURNS INTEGER AS $$
DECLARE
    v_review_id INTEGER;
    v_constraint_name TEXT;
    v_duplicate_message CONSTANT TEXT := 'You have already reviewed this product.';
BEGIN
    IF p_member_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM public.member WHERE id = p_member_id
    ) THEN
        RAISE EXCEPTION 'Your account could not be found. Please log in again.';
    END IF;

    IF p_product_id IS NULL THEN
        RAISE EXCEPTION 'Please select a product.';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM public.product WHERE id = p_product_id
    ) THEN
        RAISE EXCEPTION 'The selected product does not exist.';
    END IF;

    -- An earlier incomplete order does not qualify; one completed order does.
    IF NOT EXISTS (
        SELECT 1
        FROM public.sale_order AS so
        JOIN public.sale_order_item AS soi ON soi.sale_order_id = so.id
        WHERE so.member_id = p_member_id
            AND soi.product_id = p_product_id
            AND so.status = 'COMPLETED'
    ) THEN
        RAISE EXCEPTION 'You can only review products you have purchased in a completed order.';
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.review
        WHERE member_id = p_member_id AND product_id = p_product_id
    ) THEN
        RAISE EXCEPTION USING MESSAGE = v_duplicate_message, ERRCODE = 'RV001';
    END IF;

    IF p_rating IS NULL THEN
        RAISE EXCEPTION 'Please select a rating.';
    END IF;

    IF p_rating < 1 OR p_rating > 5
        OR p_rating <> trunc(p_rating) THEN
        RAISE EXCEPTION 'Please select a rating between 1 and 5 stars.';
    END IF;

    -- [:space:] also rejects tabs and line breaks, not just ordinary spaces.
    IF p_review_text IS NULL OR p_review_text !~ '[^[:space:]]' THEN
        RAISE EXCEPTION 'Please enter your review.';
    END IF;

    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (p_member_id, p_product_id, p_rating::SMALLINT, p_review_text)
    RETURNING id INTO v_review_id;

    RETURN v_review_id;
EXCEPTION
    WHEN unique_violation THEN
        GET STACKED DIAGNOSTICS v_constraint_name = CONSTRAINT_NAME;
        IF v_constraint_name = 'uq_review_member_product' THEN
            RAISE EXCEPTION USING MESSAGE = v_duplicate_message, ERRCODE = 'RV001';
        END IF;
        RAISE;
END;
$$ LANGUAGE PLPGSQL;

-- Returns the member's reviews with the product names, newest update first.
-- Review ID will break ties when reviews have the same updated_at value.
CREATE OR REPLACE FUNCTION public.get_reviews (
    p_member_id INTEGER
) RETURNS TABLE (
    review_id INTEGER,
    member_id INTEGER,
    product_id INTEGER,
    product_name CHARACTER VARYING(255),
    rating SMALLINT,
    review_text TEXT,
    created_at TIMESTAMP WITHOUT TIME ZONE,
    updated_at TIMESTAMP WITHOUT TIME ZONE
) AS $$
BEGIN
    IF p_member_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM public.member AS m WHERE m.id = p_member_id
    ) THEN
        RAISE EXCEPTION 'Your account could not be found. Please log in again.';
    END IF;

    RETURN QUERY
    SELECT r.id, r.member_id, r.product_id, p.name, r.rating,
        r.review_text, r.created_at, r.updated_at
    FROM public.review AS r
    JOIN public.product AS p ON p.id = r.product_id
    WHERE r.member_id = p_member_id
    ORDER BY r.updated_at DESC, r.id DESC;
END;
$$ LANGUAGE PLPGSQL;

-- Updates only the review owner's rating and text; comments remain attached.
CREATE OR REPLACE FUNCTION public.update_review (
    p_member_id INTEGER,
    p_review_id INTEGER,
    p_rating NUMERIC,
    p_review_text TEXT
) RETURNS INTEGER AS $$
DECLARE
    v_owner_id INTEGER;
    v_review_id INTEGER;
BEGIN
    IF p_member_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM public.member AS m WHERE m.id = p_member_id
    ) THEN
        RAISE EXCEPTION 'Your account could not be found. Please log in again.';
    END IF;

    IF p_review_id IS NULL THEN
        RAISE EXCEPTION 'Please select a review to update.';
    END IF;

    -- Lock the row so ownership and existence cannot change before the update.
    SELECT r.member_id INTO v_owner_id
    FROM public.review AS r
    WHERE r.id = p_review_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'The selected review does not exist.';
    END IF;

    IF v_owner_id <> p_member_id THEN
        RAISE EXCEPTION 'You can only update your own reviews.';
    END IF;

    IF p_rating IS NULL THEN
        RAISE EXCEPTION 'Please select a rating.';
    END IF;

    IF p_rating < 1 OR p_rating > 5
        OR p_rating <> trunc(p_rating) THEN
        RAISE EXCEPTION 'Please select a rating between 1 and 5 stars.';
    END IF;

    IF p_review_text IS NULL OR p_review_text !~ '[^[:space:]]' THEN
        RAISE EXCEPTION 'Please enter your review.';
    END IF;

    -- Use the time of the actual write, including after waiting for a row lock.
    UPDATE public.review AS r
    SET rating = p_rating::SMALLINT,
        review_text = p_review_text,
        updated_at = clock_timestamp()
    WHERE r.id = p_review_id AND r.member_id = p_member_id
    RETURNING r.id INTO v_review_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'The selected review does not exist.';
    END IF;

    RETURN v_review_id;
END;
$$ LANGUAGE PLPGSQL;

-- Permanently deletes a review owned by the member; its comments cascade.
CREATE OR REPLACE FUNCTION public.delete_review (
    p_member_id INTEGER,
    p_review_id INTEGER
) RETURNS INTEGER AS $$
DECLARE
    v_owner_id INTEGER;
    v_review_id INTEGER;
BEGIN
    IF p_member_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM public.member AS m WHERE m.id = p_member_id
    ) THEN
        RAISE EXCEPTION 'Your account could not be found. Please log in again.';
    END IF;

    IF p_review_id IS NULL THEN
        RAISE EXCEPTION 'Please select a review to delete.';
    END IF;

    -- Lock the review so ownership and existence cannot change before deletion.
    SELECT r.member_id INTO v_owner_id
    FROM public.review AS r
    WHERE r.id = p_review_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'The selected review does not exist.';
    END IF;

    IF v_owner_id <> p_member_id THEN
        RAISE EXCEPTION 'You can only delete your own reviews.';
    END IF;

    -- The comment.review_id foreign key removes comments and nested replies.
    DELETE FROM public.review AS r
    WHERE r.id = p_review_id AND r.member_id = p_member_id
    RETURNING r.id INTO v_review_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'The selected review does not exist.';
    END IF;

    RETURN v_review_id;
END;
$$ LANGUAGE PLPGSQL;

-- Returns all reviews for a product, including their authors and whether the requesting member may add a top-level comment to each review.
CREATE OR REPLACE FUNCTION public.get_product_reviews (
    p_member_id INTEGER,
    p_product_id INTEGER
) RETURNS TABLE (
    review_id INTEGER,
    member_id INTEGER,
    username CHARACTER VARYING(50),
    product_id INTEGER,
    product_name CHARACTER VARYING(255),
    rating SMALLINT,
    review_text TEXT,
    created_at TIMESTAMP WITHOUT TIME ZONE,
    updated_at TIMESTAMP WITHOUT TIME ZONE,
    can_comment BOOLEAN
) AS $$
BEGIN
    IF p_member_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM public.member AS m WHERE m.id = p_member_id
    ) THEN
        RAISE EXCEPTION 'Your account could not be found. Please log in again.';
    END IF;

    IF p_product_id IS NULL THEN
        RAISE EXCEPTION 'Please select a product.';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM public.product AS p WHERE p.id = p_product_id
    ) THEN
        RAISE EXCEPTION 'The selected product does not exist.';
    END IF;

    RETURN QUERY
    SELECT r.id, r.member_id, m.username, r.product_id, p.name,
        r.rating, r.review_text, r.created_at, r.updated_at,
        (r.member_id <> p_member_id)
    FROM public.review AS r
    JOIN public.member AS m ON m.id = r.member_id
    JOIN public.product AS p ON p.id = r.product_id
    WHERE r.product_id = p_product_id
    ORDER BY r.updated_at DESC, r.id DESC;
END;
$$ LANGUAGE PLPGSQL;
