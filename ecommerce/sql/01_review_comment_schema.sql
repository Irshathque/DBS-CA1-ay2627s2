-- ============================================
-- REVIEW AND COMMENT SCHEMA
-- ============================================
-- This standalone script only creates the review/comment objects. It does not
-- drop, recreate or modify the existing member, member_role, product,
-- sale_order or sale_order_item tables, and assumes those tables already exist.

CREATE TABLE IF NOT EXISTS public.review (
    id SERIAL PRIMARY KEY,
    member_id INTEGER NOT NULL,
    product_id INTEGER NOT NULL,
    rating SMALLINT NOT NULL,
    review_text TEXT NOT NULL,
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT now(),
    updated_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT now(),
    CONSTRAINT fk_review_member FOREIGN KEY (member_id) REFERENCES public.member(id),
    CONSTRAINT fk_review_product FOREIGN KEY (product_id) REFERENCES public.product(id),
    CONSTRAINT ck_review_rating CHECK (rating BETWEEN 1 AND 5),
    CONSTRAINT ck_review_text_not_blank CHECK (length(btrim(review_text)) > 0),
    CONSTRAINT uq_review_member_product UNIQUE (member_id, product_id)
);

CREATE INDEX IF NOT EXISTS ix_review_product_id ON public.review(product_id);

CREATE TABLE IF NOT EXISTS public.comment (
    id SERIAL PRIMARY KEY,
    review_id INTEGER NOT NULL,
    member_id INTEGER NOT NULL,
    parent_comment_id INTEGER,
    comment_text TEXT,
    created_at TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT now(),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMP WITHOUT TIME ZONE,
    CONSTRAINT fk_comment_review FOREIGN KEY (review_id)
        REFERENCES public.review(id) ON DELETE CASCADE,
    CONSTRAINT fk_comment_member FOREIGN KEY (member_id) REFERENCES public.member(id),
    CONSTRAINT uq_comment_id_review UNIQUE (id, review_id),
    CONSTRAINT fk_comment_parent_review FOREIGN KEY (parent_comment_id, review_id)
        REFERENCES public.comment(id, review_id) ON DELETE SET NULL (parent_comment_id),
    CONSTRAINT ck_comment_text_state CHECK (
        (is_deleted = FALSE AND comment_text IS NOT NULL
            AND length(btrim(comment_text)) > 0 AND deleted_at IS NULL)
        OR
        (is_deleted = TRUE AND comment_text IS NULL AND deleted_at IS NOT NULL)
    ),
    CONSTRAINT ck_comment_parent_not_self CHECK (parent_comment_id IS NULL OR parent_comment_id <> id)
);

CREATE INDEX IF NOT EXISTS ix_comment_review_id ON public.comment(review_id);
CREATE INDEX IF NOT EXISTS ix_comment_parent_comment_id ON public.comment(parent_comment_id);
