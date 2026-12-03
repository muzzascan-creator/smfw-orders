-- Read-only: lists orders that look like a double tap, an identical order from the same login and customer created
-- within 10 seconds of an earlier one. Changes nothing. Paste into Supabase > SQL Editor and press Run.
select d.number as duplicate_no, o.number as first_no, c.name as customer, d.status, d.required_date,
       round(extract(epoch from d.created_at - o.created_at)::numeric, 1) as seconds_apart,
       d.emailed_at is not null as dup_emailed, d.csv_at is not null as dup_has_csv
  from public.orders d
  join public.orders o on o.id <> d.id
   and o.created_by is not distinct from d.created_by
   and o.customer_id is not distinct from d.customer_id
   and o.required_date is not distinct from d.required_date
   and o.lines = d.lines
   and o.created_at <= d.created_at and o.created_at > d.created_at - interval '10 seconds'
   and o.number < d.number
  left join public.customers c on c.id = d.customer_id
 order by d.created_at desc;
