-- gold must not contain any column called user_id and reviewer_sk must not equal the raw id
select r.review_id from {{ ref('fct_review') }} r
join {{ ref('silver_amazon_review') }} s using (review_id) where r.reviewer_sk = s.user_id
