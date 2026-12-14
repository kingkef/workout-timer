alter table workout_private.history add column deleted_ids jsonb not null default '{}'::jsonb;

create or replace function public.workout_sync(expected bigint default null, payload jsonb default null)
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
    if exists (select 1 from jsonb_array_elements(payload) w where row_data.deleted_ids ? (w->>'id')) then
      raise exception 'Deleted workout. Refresh and retry';
    end if;
    update workout_private.history set entries=payload,revision=revision+1
      where owner=uid returning * into row_data;
  end if;
  return jsonb_build_object('revision',row_data.revision,'entries',row_data.entries,'deleted',row_data.deleted_ids);
end;
$$;
revoke all on function public.workout_sync(bigint,jsonb) from public, anon;
grant execute on function public.workout_sync(bigint,jsonb) to authenticated;

create function public.remove_workout(workout_id uuid)
returns boolean language plpgsql security invoker set search_path = '' as $$
declare uid uuid := auth.uid();
begin
  if uid is null or workout_id is null then raise exception 'Sign in and select a workout'; end if;
  insert into workout_private.history(owner) values(uid) on conflict do nothing;
  update workout_private.history h set
    entries=coalesce((select jsonb_agg(item order by n) from jsonb_array_elements(h.entries) with ordinality as t(item,n)
      where (item->>'id') is distinct from workout_id::text),'[]'::jsonb),
    deleted_ids=deleted_ids || jsonb_build_object(workout_id::text,true),
    revision=revision+1
    where owner=uid;
  return found;
end;
$$;
revoke all on function public.remove_workout(uuid) from public, anon;
grant execute on function public.remove_workout(uuid) to authenticated;