-- Run once in a dedicated Supabase project. Account data is accessible only through this RPC.
begin;
create schema if not exists workout_private;
revoke all on schema workout_private from public, anon, authenticated;
create table workout_private.history (
  owner uuid primary key references auth.users(id) on delete cascade,
  revision bigint not null default 0,
  entries jsonb not null default '[]'::jsonb
);
alter table workout_private.history enable row level security;
revoke all on workout_private.history from public, anon, authenticated;
grant usage on schema workout_private to authenticated;
grant select, insert, update on workout_private.history to authenticated;
create policy own_history on workout_private.history for all to authenticated
 using (owner = (select auth.uid())) with check (owner = (select auth.uid()));

-- Serialize writes per account. Reject stale snapshots instead of losing a concurrent edit.
create function public.workout_sync(expected bigint default null, payload jsonb default null)
returns jsonb language plpgsql security invoker set search_path = '' as $$
declare
  uid uuid := auth.uid();
  row_data workout_private.history%rowtype;
begin
  if uid is null then raise exception 'Sign in required'; end if;
  insert into workout_private.history(owner) values(uid) on conflict do nothing;
  select * into row_data from workout_private.history where owner=uid for update;
  if payload is not null then
    if expected is distinct from row_data.revision then raise exception 'Refresh and retry'; end if;
    if jsonb_typeof(payload) <> 'array' or octet_length(payload::text) > 5000000 then
      raise exception 'Invalid snapshot or size over 5 MB';
    end if;
    update workout_private.history set entries=payload,revision=revision+1
      where owner=uid returning * into row_data;
  end if;
  return jsonb_build_object('revision',row_data.revision,'entries',row_data.entries);
end;
$$;
revoke all on function public.workout_sync(bigint,jsonb) from public, anon;
grant execute on function public.workout_sync(bigint,jsonb) to authenticated;
commit;
