-- 대시보드 숫자에서 분실·폐기 책 빼기(2026-12-22)
--   도서 삭제가 폐기(행은 남음)로 바뀌어, 그대로 두면 폐기한 책이 장서 수·분류별 장서·라벨 미출력에 계속 잡힌다.
--   장서 수는 메인 공개 함수(public_home)와 같은 기준(분실·폐기 제외).
--   라벨 미출력: 라벨을 뽑기 전에 폐기한 책(잘못 등록한 책)이 미출력으로 영원히 남지 않게.
create or replace function public.dashboard_stats() returns jsonb
language sql stable security invoker set search_path = public as $$
  select jsonb_build_object(
    'totalBooks', (select count(*) from books where status not in ('lost', 'discarded')),
    'loanedBooks', (select count(*) from books where status = 'loaned'),
    'overdueLoans', (select count(*) from loans where returned_at is null and coalesce(extended_due_at, due_at) < kst_today()),
    'unprintedLabels', (select count(*) from books where not spine_label_printed and status not in ('lost', 'discarded')),
    'totalMembers', (select count(*) from members where deleted_at is null),
    'todayLoans', (select count(*) from loans where loaned_at >= kst_today()),
    'todayReturns', (select count(*) from loans where returned_at >= kst_today()),
    'category', (
      select jsonb_agg(coalesce(c.n, 0) order by d.k)
      from generate_series(0, 9) as d(k)
      left join (select left(class_no, 1) as k, count(*) as n from books
                  where class_no ~ '^[0-9]' and status not in ('lost', 'discarded') group by 1) c
        on c.k = d.k::text
    )
  )
$$;
