# Review and comment design assumptions

The ST0525 DBS CA1 brief requires reviews only after a completed purchase, ownership checks for review changes and comment deletion, a restriction on review authors posting top-level comments, support for replies, and removal of all comments when a review is deleted. These are assignment requirements, not assumptions. The choices below fill in details the brief leaves open. The SQL schema already supports some of them; business rules still need PostgreSQL functions or procedures.

## Review assumptions

| Assumption | Why | How it is handled |
| --- | --- | --- |
| One review per member per product | Repeat purchases should not produce duplicate reviews; members can update an existing review. | **In schema:** `UNIQUE (member_id, product_id)`. |
| Whole-number rating from 1 to 5 | Gives a simple five-star scale without fractional or out-of-range ratings. | **In schema:** `SMALLINT` and rating `CHECK`. |
| Non-blank review text | Empty feedback does not help other shoppers. | **In schema:** `review_text NOT NULL` and a trimmed-text `CHECK`. |
| One completed order is enough to qualify | The brief requires a completed purchase, but not a separate review for each order. | **Planned:** `create_review` checks for the member and product in an order with `status = 'COMPLETED'`. |
| Record creation and modification times | Helps users see when a review was created or edited and when a comment was posted. | **In schema:** reviews have `created_at` and `updated_at`; comments have `created_at`. `deleted_at` records comment deletion. **Planned:** update `updated_at` when editing a review. |

## Comment and reply assumptions

| Assumption | Why | How it is handled |
| --- | --- | --- |
| Replies may have multiple levels | Keeps replies to replies in the same discussion. | **In schema:** `parent_comment_id` points to another comment; `NULL` means top-level. The composite foreign key keeps a reply in its parent's review. |
| Non-blank active comment text | Prevents empty or meaningless comments. | **Verified schema:** `ck_comment_text_state` requires non-NULL, non-blank text and a NULL `deleted_at` for active comments. Deleted comments require NULL text and a non-NULL `deleted_at`. Routine validation remains **planned**. |
| Deleting one comment keeps its replies | Replies may belong to other members and should remain visible. The original comment text should be removed. | **In schema:** `is_deleted`, nullable `comment_text`, and `deleted_at`. **Planned:** the delete routine sets the deleted flag and timestamp and clears the text. |
| Reject repeated deletion of a deleted comment | Avoids unnecessary updates and gives the member a clear explanation. | **Planned:** `delete_comment` checks `is_deleted` before updating the row. |
| Show a placeholder for a deleted comment | Explains why replies remain under a comment with no original text. | **Planned:** display `This comment was deleted by its author.` without storing it as `comment_text`. |
| No new replies directly to a deleted comment | Existing discussion stays readable without reopening a removed comment. | **Planned:** `create_comment` rejects a deleted parent. |
| Physical deletion of a parent preserves replies | Accidentally removing a parent should not erase other members' contributions. | **In schema:** the parent FK sets only `parent_comment_id` to `NULL`; direct replies then become top-level. Normal individual deletion will use soft deletion. |

Deleting an **entire review** is an assignment requirement, not an assumption: its `ON DELETE CASCADE` foreign key permanently removes all comments and replies on that review.

## Schema testing and remaining work

The pgAdmin run of [02_schema_tests.sql](../ecommerce/sql/02_schema_tests.sql) passed all **31 schema validation tests with zero failures**. It verified that soft deletion removes the original text while preserving nested reply links, physical parent deletion preserves direct replies with a NULL parent ID, and deleting a review cascades to all its comments and replies. The test transaction was rolled back, so its test data changes were not kept.

Completed-purchase eligibility, review/comment ownership, review-author commenting restrictions, repeated-deletion handling, and rejecting new replies to deleted comments still require **planned PostgreSQL functions or procedures**. Passing schema tests does not verify these business rules or application behavior. The application will later pass the authenticated member ID, display database errors, and render the deleted-comment placeholder.
