-- 044: refuse a duplicate order sent by a double tap.
-- If the same login inserts an order identical to one it inserted in the last 10 seconds (same customer, status,
-- required date, lines, special requirements and buyer's notes), the second one is refused, so it never reaches the
-- Inbox, Pending, the Received tab, the supplier email or a CSV. The app treats that refusal as "already sent" and shows
-- the order that was kept. Saving changes to an existing order (an update) is never affected.
-- Two taps arriving at the very same instant are handled too: the second waits for the first to finish, then sees it.
-- Orders already in the database are left alone. Safe to run more than once.
create or replace function public.orders_no_duplicate() returns trigger
language plpgsql security definer set search_path = public as $$
declare dup integer;
begin
  -- One insert at a time per login and customer, so two identical orders sent together can't both slip through.
  perform pg_advisory_xact_lock(hashtextextended(coalesce(new.created_by::text, '') || '/' || coalesce(new.customer_id::text, ''), 44));
  select o.number into dup from public.orders o
   where o.created_by is not distinct from new.created_by
     and o.customer_id is not distinct from new.customer_id
     and o.status = new.status
     and o.required_date is not distinct from new.required_date
     and o.lines = new.lines
     and o.special is not distinct from new.special
     and o.customer_notes is not distinct from new.customer_notes
     and o.created_at > now() - interval '10 seconds'
   order by o.created_at desc limit 1;
  if dup is not null then
    raise exception 'Duplicate order: Order SO-% already went through a moment ago, so it wasn''t created twice.', lpad(dup::text, 4, '0');
  end if;
  return new;
end $$;
drop trigger if exists orders_no_duplicate on public.orders;
create trigger orders_no_duplicate before insert on public.orders
  for each row execute function public.orders_no_duplicate();
select 'OK: a duplicate order sent within 10 seconds is refused' as result;
