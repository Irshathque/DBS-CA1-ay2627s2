-- HydroMax CA1 - manual cleanup for the final Postman collection.
SELECT id, member_id, product_id, rating, review_text, created_at
FROM public.review
WHERE member_id = 2
  AND product_id = 1;

DELETE FROM public.review AS r
WHERE r.member_id = 2
  AND r.product_id = 1
  AND r.review_text = 'Postman CA1 create-review test v2'
  AND NOT EXISTS (SELECT 1 FROM public.comment AS c WHERE c.review_id = r.id)
RETURNING r.id, r.member_id, r.product_id, r.review_text;
