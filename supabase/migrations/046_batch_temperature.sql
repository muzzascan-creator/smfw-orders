-- 046: Temperature check. Every line that needs a batch code (pack ticked Batch Code in Products, on a Conventional
-- order for No customer, ticked Received) now also needs the temperature it arrived at, in °C. It is kept with the
-- batch code in batch_codes.temperature (shown on the admin Batch Code tab) and on the order line itself.
-- Needs 030 first. Run once in Supabase: SQL Editor > New query > paste > Run. Safe to run again.
-- The temperature is only required when the app sends one (the updated app always does), so it does not matter
-- whether this is run before or after the updated app goes live.
alter table public.batch_codes add column if not exists temperature numeric(5,1);

create or replace function public.save_receipt(order_id uuid, items jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare o public.orders; l jsonb; it jsonb; result jsonb := '[]'; need boolean; flagged boolean; got boolean; code text; who text;
  asks_temp boolean; temp_txt text; temp numeric;
begin
  if not (public.is_receiver() or public.is_admin()) then raise exception 'Only receivers can record deliveries'; end if;
  select * into o from public.orders where id = order_id for update;
  if o.id is null then raise exception 'Order not found'; end if;
  if o.received_at is not null then raise exception 'This order is already marked received'; end if;
  need := public.needs_batch(o);
  select coalesce(nullif(full_name, ''), email) into who from public.profiles where id = auth.uid();
  for l in select * from jsonb_array_elements(o.lines) loop
    select x into it from jsonb_array_elements(items) x where x->>'pack_id' = l->>'pack_id' limit 1;
    if it is not null then
      got := coalesce((it->>'received')::boolean, false) and not coalesce((it->>'undelivered')::boolean, false);
      code := nullif(trim(coalesce(it->>'batch', '')), '');
      asks_temp := it ? 'temp';
      temp_txt := replace(nullif(trim(coalesce(it->>'temp', '')), ''), ',', '.');
      temp := null;
      select coalesce(k.batch_code, false) into flagged from public.product_packs k where k.id = (l->>'pack_id')::uuid;
      if need and coalesce(flagged, false) and got then
        if code is null then raise exception 'Enter the batch code for %', coalesce(l->>'product_name', 'every ticked line'); end if;
        if temp_txt is not null then
          if temp_txt !~ '^-?\d{1,3}(\.\d)?$' then
            raise exception 'The temperature for % must be a number of degrees, like 4 or 3.5 or -18', coalesce(l->>'product_name', 'a line');
          end if;
          temp := temp_txt::numeric;
        elsif asks_temp then
          raise exception 'Enter the temperature for %', coalesce(l->>'product_name', 'every ticked line');
        end if;
        insert into public.batch_codes (order_id, pack_id, product_name, pack_name, qty, code, temperature, entered_by)
        values (order_id, (l->>'pack_id')::uuid, l->>'product_name', l->>'pack_name', greatest(0, coalesce((it->>'qty')::int, 0)), code, temp, who)
        on conflict on constraint batch_codes_order_id_pack_id_key do update set
          code = excluded.code, qty = excluded.qty, entered_by = excluded.entered_by,
          temperature = coalesce(excluded.temperature, batch_codes.temperature),
          entered_at = case when batch_codes.code is distinct from excluded.code then now() else batch_codes.entered_at end;
        if temp is null then select b.temperature into temp from public.batch_codes b where b.order_id = save_receipt.order_id and b.pack_id = (l->>'pack_id')::uuid; end if;
      else
        code := null; temp := null;
        delete from public.batch_codes b where b.order_id = save_receipt.order_id and b.pack_id = (l->>'pack_id')::uuid;
      end if;
      l := (l - 'batch_code' - 'temperature') || jsonb_build_object(
        'ordered_qty', coalesce(l->'ordered_qty', l->'qty'),
        'qty', greatest(0, coalesce((it->>'qty')::int, 0)),
        'undelivered', coalesce((it->>'undelivered')::boolean, false),
        'received', got)
        || case when code is null then '{}'::jsonb else jsonb_build_object('batch_code', code) end
        || case when temp is null then '{}'::jsonb else jsonb_build_object('temperature', temp) end;
    end if;
    result := result || jsonb_build_array(l);
  end loop;
  update public.orders set lines = result where id = order_id;
end $$;
grant execute on function public.save_receipt(uuid, jsonb) to authenticated;

select 'OK: temperature checks ready' as result;
