-- 인기 도서의 "N권 소장" = 지금 장서에 있는 복본 수(2026-12-25)
--   예전에는 그 기간에 대출된 적 있는 복본 수를 세서, 폐기·분실한 복본도 "소장"으로 잡혔다.
--   대출 횟수(순위)는 실제 기록이므로 폐기된 복본의 대출도 그대로 센다.
--   같은 책 = 띄어쓰기를 무시한 서명(순위 묶음과 같은 기준). 장서 기준은 dashboard_stats와 같게 분실·폐기 제외.
create or replace function public.loan_rankings(p_from timestamptz, p_limit integer default 10) returns jsonb
language sql stable security invoker set search_path = public as $$
  select jsonb_build_object(
    'books', coalesce((
      select jsonb_agg(jsonb_build_object('title', x.title, 'author', x.author, 'loans', x.loans,
               'copies', (select count(*)::int from books c
                           where regexp_replace(c.title, '\s', '', 'g') = x.k
                             and c.status not in ('lost', 'discarded')))
             order by x.loans desc, x.title)
      from (
        select regexp_replace(b.title, '\s', '', 'g') as k, min(b.title) as title, min(b.author) as author, count(*)::int as loans
        from loans l join books b on b.id = l.book_id
        where p_from is null or l.loaned_at >= p_from
        group by 1
        order by count(*) desc, min(b.title)
        limit p_limit
      ) x), '[]'::jsonb),
    'members', coalesce((
      select jsonb_agg(to_jsonb(y) order by y.loans desc, y.name)
      from (
        select mask_name(m.name) as name, count(*)::int as loans
        from loans l join members m on m.id = l.member_id
        where (p_from is null or l.loaned_at >= p_from) and m.deleted_at is null
        group by m.id, m.name
        order by count(*) desc, m.id
        limit p_limit
      ) y), '[]'::jsonb)
  )
$$;
