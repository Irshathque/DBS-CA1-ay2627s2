-- ============================================
-- COMMENT FUNCTIONS
-- ============================================

-- Creates a top-level comment or a reply on an existing review.
-- Lock the review before the parent comment so concurrent deletion or
-- soft deletion cannot change the checked rows before insertion.
CREATE OR REPLACE FUNCTION public.create_comment (
    p_member_id INTEGER,
    p_review_id INTEGER,
    p_comment_text TEXT,
    p_parent_comment_id INTEGER DEFAULT NULL
) RETURNS INTEGER AS $$
DECLARE
    v_review_author_id INTEGER;
    v_parent_review_id INTEGER;
    v_parent_member_id INTEGER;
    v_parent_is_deleted BOOLEAN;
    v_comment_id INTEGER;
BEGIN
    IF p_member_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM public.member AS m WHERE m.id = p_member_id
    ) THEN
        RAISE EXCEPTION 'Your account could not be found. Please log in again.';
    END IF;

    IF p_review_id IS NULL THEN
        RAISE EXCEPTION 'Please select a review to comment on.';
    END IF;

    -- This lock blocks review deletion until the comment has been inserted.
    SELECT r.member_id INTO v_review_author_id
    FROM public.review AS r
    WHERE r.id = p_review_id
    FOR KEY SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'The selected review does not exist.';
    END IF;

    IF p_comment_text IS NULL OR p_comment_text !~ '[^[:space:]]' THEN
        RAISE EXCEPTION 'Please enter a comment.';
    END IF;

    IF p_parent_comment_id IS NULL THEN
        IF v_review_author_id = p_member_id THEN
            RAISE EXCEPTION 'You cannot post a top-level comment on your own review.';
        END IF;
    ELSE
        -- FOR SHARE also blocks a concurrent soft delete of the parent.
        SELECT c.review_id, c.member_id, c.is_deleted
        INTO v_parent_review_id, v_parent_member_id, v_parent_is_deleted
        FROM public.comment AS c
        WHERE c.id = p_parent_comment_id
        FOR SHARE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'The comment you are replying to does not exist.';
        END IF;

        IF v_parent_review_id <> p_review_id THEN
            RAISE EXCEPTION 'You can only reply to comments on the same review.';
        END IF;

        IF v_parent_is_deleted THEN
            RAISE EXCEPTION 'You cannot reply to a deleted comment.';
        END IF;

        IF p_member_id = v_review_author_id AND v_parent_member_id = p_member_id THEN
            RAISE EXCEPTION 'You can only reply to other members'' comments on your own review.';
        END IF;
    END IF;

    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (p_review_id, p_member_id, p_parent_comment_id, p_comment_text)
    RETURNING id INTO v_comment_id;

    RETURN v_comment_id;
END;
$$ LANGUAGE PLPGSQL;

-- Returns a flat list; parent_comment_id lets the page display every reply level.
-- Deleted parents remain in the list, but their original text is never returned.
CREATE OR REPLACE FUNCTION public.get_comments (
    p_member_id INTEGER,
    p_review_id INTEGER
) RETURNS TABLE (
    comment_id INTEGER,
    review_id INTEGER,
    member_id INTEGER,
    username CHARACTER VARYING(50),
    parent_comment_id INTEGER,
    comment_text TEXT,
    created_at TIMESTAMP WITHOUT TIME ZONE,
    is_deleted BOOLEAN,
    deleted_at TIMESTAMP WITHOUT TIME ZONE,
    can_reply BOOLEAN,
    can_delete BOOLEAN
) AS $$
DECLARE
    v_review_author_id INTEGER;
BEGIN
    IF p_member_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM public.member AS m WHERE m.id = p_member_id
    ) THEN
        RAISE EXCEPTION 'Your account could not be found. Please log in again.';
    END IF;

    IF p_review_id IS NULL THEN
        RAISE EXCEPTION 'Please select a review to view comments.';
    END IF;

    SELECT r.member_id INTO v_review_author_id
    FROM public.review AS r
    WHERE r.id = p_review_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'The selected review does not exist.';
    END IF;

    RETURN QUERY
    SELECT c.id, c.review_id, c.member_id, m.username,
        c.parent_comment_id,
        CASE WHEN c.is_deleted THEN NULL::TEXT ELSE c.comment_text END,
        c.created_at, c.is_deleted, c.deleted_at,
        (NOT c.is_deleted AND
            (p_member_id <> v_review_author_id OR c.member_id <> p_member_id)),
        (NOT c.is_deleted AND c.member_id = p_member_id)
    FROM public.comment AS c
    JOIN public.member AS m ON m.id = c.member_id
    WHERE c.review_id = p_review_id
    ORDER BY c.created_at, c.id;
END;
$$ LANGUAGE PLPGSQL;

-- Soft-deletes only the member's own comment; existing replies stay linked.
CREATE OR REPLACE FUNCTION public.delete_comment (
    p_member_id INTEGER,
    p_comment_id INTEGER
) RETURNS INTEGER AS $$
DECLARE
    v_review_id INTEGER;
    v_owner_id INTEGER;
    v_is_deleted BOOLEAN;
    v_comment_id INTEGER;
BEGIN
    IF p_member_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM public.member AS m WHERE m.id = p_member_id
    ) THEN
        RAISE EXCEPTION 'Your account could not be found. Please log in again.';
    END IF;

    IF p_comment_id IS NULL THEN
        RAISE EXCEPTION 'Please select a comment to delete.';
    END IF;

    -- Find the review without locking the comment, then lock in review-first order.
    SELECT c.review_id INTO v_review_id
    FROM public.comment AS c
    WHERE c.id = p_comment_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'The selected comment does not exist.';
    END IF;

    -- Keep the review in place while the comment is checked and updated.
    PERFORM 1 FROM public.review AS r
    WHERE r.id = v_review_id
    FOR KEY SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'The selected comment does not exist.';
    END IF;

    -- FOR UPDATE waits for a concurrent reply's parent check to finish.
    SELECT c.member_id, c.is_deleted INTO v_owner_id, v_is_deleted
    FROM public.comment AS c
    WHERE c.id = p_comment_id AND c.review_id = v_review_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'The selected comment does not exist.';
    END IF;

    IF v_owner_id <> p_member_id THEN
        RAISE EXCEPTION 'You can only delete your own comments.';
    END IF;

    IF v_is_deleted THEN
        RAISE EXCEPTION 'This comment has already been deleted.';
    END IF;

    -- Clear the original text while retaining the row and every reply link.
    UPDATE public.comment AS c
    SET is_deleted = TRUE,
        comment_text = NULL,
        deleted_at = clock_timestamp()
    WHERE c.id = p_comment_id AND c.review_id = v_review_id
        AND c.member_id = p_member_id AND c.is_deleted = FALSE
    RETURNING c.id INTO v_comment_id;

    RETURN v_comment_id;
END;
$$ LANGUAGE PLPGSQL;
