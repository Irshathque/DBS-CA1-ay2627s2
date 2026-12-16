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
| Non-blank active comment text | Prevents empty or meaningless comments. | **In schema:** a text-state `CHECK` rejects blank strings, but currently permits `NULL` for active comments; see the implementation note. **Planned:** `create_comment` validates text and the constraint is corrected. |
| Deleting one comment keeps its replies | Replies may belong to other members and should remain visible. The original comment text should be removed. | **In schema:** `is_deleted`, nullable `comment_text`, and `deleted_at`. **Planned:** the delete routine sets the deleted flag and timestamp and clears the text. |
| Reject repeated deletion of a deleted comment | Avoids unnecessary updates and gives the member a clear explanation. | **Planned:** `delete_comment` checks `is_deleted` before updating the row. |
| Show a placeholder for a deleted comment | Explains why replies remain under a comment with no original text. | **Planned:** display `This comment was deleted by its author.` without storing it as `comment_text`. |
| No new replies directly to a deleted comment | Existing discussion stays readable without reopening a removed comment. | **Planned:** `create_comment` rejects a deleted parent. |
| Physical deletion of a parent preserves replies | Accidentally removing a parent should not erase other members' contributions. | **In schema:** the parent FK sets only `parent_comment_id` to `NULL`; direct replies then become top-level. Normal individual deletion will use soft deletion. |

Deleting an **entire review** is an assignment requirement, not an assumption: its `ON DELETE CASCADE` foreign key permanently removes all comments and replies on that review.

## Implementation note

The review-author commenting rule and the restrictions on who may change or delete reviews and comments are requirements from the brief. They will be checked in PostgreSQL functions or procedures, alongside completed-purchase validation. The application will pass the authenticated member ID and display database error messages. These routines and the deleted-comment display are not implemented yet.

The current comment `CHECK` constraint does not fully reject `NULL` text on an *active* comment because PostgreSQL permits an unknown `CHECK` result. This needs an explicit `comment_text IS NOT NULL` condition in a later schema correction; the proposed routine will also reject blank active text.
