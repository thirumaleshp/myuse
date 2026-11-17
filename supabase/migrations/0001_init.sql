create table devices (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users,
  name text not null,
  platform text not null,
  created_at timestamptz default now(),
  last_seen_at timestamptz
);

create table app_usage (
  device_id uuid not null references devices on delete cascade,
  user_id uuid not null,
  day date not null,
  app_id text not null,
  app_name text not null,
  seconds int not null,
  updated_at timestamptz default now(),
  primary key (device_id, day, app_id)
);

create index on app_usage(user_id, day);

create function set_updated_at() returns trigger
language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger app_usage_set_updated_at before update on app_usage
  for each row execute function set_updated_at();

alter table devices enable row level security;
alter table app_usage enable row level security;

create policy devices_select on devices for select
  using (user_id = auth.uid());
create policy devices_insert on devices for insert
  with check (user_id = auth.uid());
create policy devices_update on devices for update
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy devices_delete on devices for delete
  using (user_id = auth.uid());

create policy app_usage_select on app_usage for select
  using (user_id = auth.uid());
create policy app_usage_insert on app_usage for insert
  with check (
    user_id = auth.uid()
    and exists (select 1 from devices d
                where d.id = device_id and d.user_id = auth.uid())
  );
create policy app_usage_update on app_usage for update
  using (user_id = auth.uid())
  with check (
    user_id = auth.uid()
    and exists (select 1 from devices d
                where d.id = device_id and d.user_id = auth.uid())
  );
create policy app_usage_delete on app_usage for delete
  using (user_id = auth.uid());

grant select, insert, update, delete on devices to authenticated;
grant select, insert, update, delete on app_usage to authenticated;
