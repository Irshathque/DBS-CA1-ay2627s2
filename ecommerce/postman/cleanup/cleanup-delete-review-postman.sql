-- Preview both fixture pairs. A different review in either pair blocks cleanup.
SELECT id, member_id, product_id, rating, review_text, created_at
FROM public.review
WHERE (member_id = 3 AND product_id = 2)
   OR (member_id = 5 AND product_id = 4);

-- An interrupted run may leave Janet's original or replacement review.
-- Delete only exact test markers, and never delete a review with comments.
DELETE FROM public.review AS r
WHERE (
    (r.member_id = 3
        AND r.product_id = 2
        AND r.review_text = 'Postman CA1 delete-review Janet original v1')
    OR
    (r.member_id = 3
        AND r.product_id = 2
        AND r.review_text = 'Postman CA1 delete-review Janet replacement v1')
    OR
    (r.member_id = 5
        AND r.product_id = 4
        AND r.review_text = 'Postman CA1 delete-review Sarah fixture v1')
)
AND NOT EXISTS (SELECT 1 FROM public.comment AS c WHERE c.review_id = r.id)
RETURNING r.id, r.member_id, r.product_id, r.review_text;
