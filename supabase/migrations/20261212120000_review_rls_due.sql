-- 코드 검토 반영(2026-12-12)
-- 1) RLS 정책의 is_staff()를 (select ...)로 감싼다.
--    그냥 쓰면 Postgres가 줄마다 함수를 다시 실행한다(도서 목록·대시보드 숫자를 셀 때 책 수만큼 직원 명단 조회).
--    (select ...)로 감싸면 쿼리당 한 번만 계산(initPlan). 권한 규칙은 그대로다(Supabase RLS 성능 권장 방식).
drop policy "직원은 직원 명단 조회" on public.staff;
create policy "직원은 직원 명단 조회" on public.staff for select to authenticated using ((select public.is_staff()));
drop policy "직원 전체 권한" on public.books;
create policy "직원 전체 권한" on public.books for all to authenticated using ((select public.is_staff())) with check ((select public.is_staff()));
drop policy "직원 전체 권한" on public.members;
create policy "직원 전체 권한" on public.members for all to authenticated using ((select public.is_staff())) with check ((select public.is_staff()));
drop policy "직원 전체 권한" on public.loans;
create policy "직원 전체 권한" on public.loans for all to authenticated using ((select public.is_staff())) with check ((select public.is_staff()));
drop policy "직원 전체 권한" on public.posts;
create policy "직원 전체 권한" on public.posts for all to authenticated using ((select public.is_staff())) with check ((select public.is_staff()));
drop policy "직원 전체 권한" on public.post_images;
create policy "직원 전체 권한" on public.post_images for all to authenticated using ((select public.is_staff())) with check ((select public.is_staff()));
drop policy "직원 전체 권한" on public.settings;
create policy "직원 전체 권한" on public.settings for all to authenticated using ((select public.is_staff())) with check ((select public.is_staff()));

drop policy "직원 사진 올리기" on storage.objects;
create policy "직원 사진 올리기" on storage.objects for insert to authenticated
  with check (bucket_id = 'post-images' and (select public.is_staff()));
drop policy "직원 사진 수정" on storage.objects;
create policy "직원 사진 수정" on storage.objects for update to authenticated
  using (bucket_id = 'post-images' and (select public.is_staff()));
drop policy "직원 사진 삭제" on storage.objects;
create policy "직원 사진 삭제" on storage.objects for delete to authenticated
  using (bucket_id = 'post-images' and (select public.is_staff()));
drop policy "직원 사진 조회" on storage.objects;
create policy "직원 사진 조회" on storage.objects for select to authenticated
  using (bucket_id = 'post-images' and (select public.is_staff()));

-- 2) 대출 처리: 반납 예정일이 오늘보다 앞이면 거부(화면의 날짜 칸은 달력 선택만 막고 키보드 입력은 받았음 → 빌리자마자 연체).
--    나머지는 20261114120000_registering_status.sql과 같다
create or replace function public.loans_process(
  p_member_id   bigint,
  p_return_ids  bigint[],
  p_book_ids    bigint[],
  p_due_at      timestamptz,
  p_return_date date,
  p_memo        text default null
) returns jsonb
language plpgsql security invoker set search_path = public as $$
declare
  v_today   date := (now() at time zone 'Asia/Seoul')::date;
  v_ret_at  timestamptz := now();
  v_member  members;
  v_returns bigint[];
  v_freed   int := 0;
  v_active  int;
  v_bad     text;
  v_n_books int := coalesce(cardinality(p_book_ids), 0);
  v_memo    text := nullif(btrim(coalesce(p_memo, '')), '');
  v_n_ret   int;
begin
  if not public.is_staff() then raise exception '권한이 없습니다.'; end if;

  select coalesce(array_agg(id), '{}') into v_returns
    from (select id from loans
           where id = any(coalesce(p_return_ids, '{}')) and returned_at is null
           order by id
           for update) s;

  if p_return_date is not null and p_return_date <> v_today then
    if p_return_date > v_today then raise exception '반납 처리일은 미래일 수 없습니다.'; end if;
    v_ret_at := (p_return_date + time '12:00') at time zone 'Asia/Seoul';
  end if;

  if v_n_books > 0 then
    select * into v_member from members where id = p_member_id and deleted_at is null for update;
    if not found then raise exception '대출할 회원을 선택해주세요.'; end if;
    if v_member.status <> 'active' then raise exception '대출이 정지된 회원입니다.'; end if;
    if p_due_at is null then raise exception '반납 예정일을 지정해주세요.'; end if;
    if (p_due_at at time zone 'Asia/Seoul')::date < v_today then raise exception '반납 예정일은 오늘 이후여야 합니다.'; end if;

    select count(*) into v_freed from loans where id = any(v_returns) and member_id = v_member.id;
    select count(*) into v_active from loans where member_id = v_member.id and returned_at is null;
    if v_active - v_freed + v_n_books > v_member.loan_limit then
      raise exception '대출 한도(%권)를 초과합니다.', v_member.loan_limit;
    end if;

    perform 1 from books where id = any(p_book_ids) for update;
    select coalesce(b.title, '알 수 없음') into v_bad
      from unnest(p_book_ids) as t(id)
      left join books b on b.id = t.id
      left join loans l on l.id = any(v_returns) and l.book_id = t.id
     where b.id is null or (b.status <> 'available' and l.id is null) or not b.spine_label_printed
     limit 1;
    if found then raise exception '"%"은(는) 대출할 수 없는 상태입니다(등록중이면 청구기호 라벨을 먼저 출력하세요).', v_bad; end if;
  end if;

  update loans set returned_at = greatest(v_ret_at, loaned_at),
                   return_memo = coalesce(v_memo, return_memo)
   where id = any(v_returns) and returned_at is null;
  get diagnostics v_n_ret = row_count;
  update books b set status = 'available'
    from loans l where l.id = any(v_returns) and l.book_id = b.id and b.status = 'loaned';

  if v_n_books > 0 then
    insert into loans (book_id, book_reg_no, book_title, member_id, loaned_at, due_at, loan_memo)
      select b.id, b.reg_no, b.title, v_member.id, now(), p_due_at, v_memo from books b where b.id = any(p_book_ids);
    update books set status = 'loaned' where id = any(p_book_ids);
  end if;

  return jsonb_build_object('returned', v_n_ret, 'loaned', v_n_books);
end $$;
