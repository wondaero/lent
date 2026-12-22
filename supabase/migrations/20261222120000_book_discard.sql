-- 도서 삭제 → 폐기(사용자 결정 2026-12-22)
--   책 행을 지우지 않고 status = 'discarded'로 바꾼다. 대출 중인 책도 폐기할 수 있다.
--   대출 중이면 그 대출을 오늘 반납으로 끝내고 반납 메모를 남긴다
--   (책이 돌아오지 않으므로 열어 두면 회원이 계속 연체로 남아 대출이 막힘).
--   반환: 끝낸 대출 건수(0 또는 1)
create or replace function public.books_discard(p_id bigint)
returns int
language plpgsql security definer set search_path = public as $$
declare
  v_book books%rowtype;
  v_closed int;
begin
  if not public.is_staff() then raise exception '권한이 없습니다.'; end if;
  select * into v_book from books where id = p_id for update;
  if not found then raise exception '도서를 찾을 수 없습니다.'; end if;
  if v_book.status = 'discarded' then raise exception '이미 폐기된 도서입니다.'; end if;

  -- 대출 기록을 먼저 끝낸다(books_guard_loaned는 대출 기록이 없을 때만 loaned → 다른 상태를 허용)
  update loans set returned_at = greatest(now(), loaned_at),
                   return_memo = coalesce(return_memo || ' / ', '') || '도서 폐기'
   where book_id = p_id and returned_at is null;
  get diagnostics v_closed = row_count;

  update books set status = 'discarded', hold_reason = null where id = p_id;
  return v_closed;
end $$;

revoke all on function public.books_discard(bigint) from public, anon;
grant execute on function public.books_discard(bigint) to authenticated;
comment on function public.books_discard(bigint) is '도서 폐기. 대출 중이면 오늘 반납(메모 "도서 폐기")으로 끝낸 뒤 상태를 폐기로';
