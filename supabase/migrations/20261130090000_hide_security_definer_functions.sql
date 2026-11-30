-- Xử lý cảnh báo 0028/0029 của Supabase advisor: hàm SECURITY DEFINER trong
-- schema public gọi được qua /rest/v1/rpc/...
--
-- 1. handle_new_user() chỉ là hàm trigger trên auth.users. Trigger chạy không
--    cần quyền EXECUTE của người gây ra trigger, nên thu hồi hết quyền gọi.
-- 2. is_admin() cần cho policy của repair_cost_rates (policy chạy dưới quyền
--    người dùng đã đăng nhập, nên authenticated vẫn phải EXECUTE được). Chuyển
--    hàm sang schema private (không nằm trong API) rồi trỏ policy sang đó.
--
-- Chạy lại vẫn an toàn.

revoke execute on function public.handle_new_user() from public, anon, authenticated;

create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

create or replace function private.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles
    where id = (select auth.uid()) and role = 'admin'
  );
$$;

revoke execute on function private.is_admin() from public, anon;
grant execute on function private.is_admin() to authenticated;

drop policy if exists "Admin: thêm đơn giá" on public.repair_cost_rates;
create policy "Admin: thêm đơn giá" on public.repair_cost_rates
  for insert to authenticated with check ((select private.is_admin()));

drop policy if exists "Admin: sửa đơn giá" on public.repair_cost_rates;
create policy "Admin: sửa đơn giá" on public.repair_cost_rates
  for update to authenticated
  using ((select private.is_admin()))
  with check ((select private.is_admin()));

drop policy if exists "Admin: xoá đơn giá" on public.repair_cost_rates;
create policy "Admin: xoá đơn giá" on public.repair_cost_rates
  for delete to authenticated using ((select private.is_admin()));

drop function if exists public.is_admin();
