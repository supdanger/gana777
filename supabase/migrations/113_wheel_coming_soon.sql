begin;

alter table public.app_settings
  add column wheel_coming_soon boolean not null default false,
  add constraint wheel_visibility_exclusive check (not (wheel_enabled and wheel_coming_soon));

-- Los dos campos de visibilidad comparten el permiso Ruleta.
do $$
declare
  definition text := pg_get_functiondef('public.guard_app_settings_page_permissions()'::regprocedure);
  old_guard text := 'elsif changed_key = ''wheel_enabled'' then';
begin
  if strpos(definition, old_guard) = 0 then
    raise exception 'No se encontró el permiso de visibilidad de la ruleta.';
  end if;
  execute replace(definition, old_guard, 'elsif changed_key in (''wheel_enabled'', ''wheel_coming_soon'') then');
end;
$$;

create function public.set_wheel_visibility(p_mode text)
returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if public.wheel_can_manage() is distinct from true then
    raise exception using errcode = '42501', message = 'No tenés permiso para cambiar la visibilidad de la ruleta.';
  end if;
  if p_mode is null or p_mode not in ('off', 'coming_soon', 'active') then
    raise exception using errcode = '22023', message = 'Estado de la ruleta no válido.';
  end if;
  update public.app_settings
    set wheel_enabled = (p_mode = 'active'),
        wheel_coming_soon = (p_mode = 'coming_soon')
    where id;
end;
$$;
revoke all on function public.set_wheel_visibility(text) from public, anon, authenticated;
grant execute on function public.set_wheel_visibility(text) to authenticated;

create or replace function public.set_wheel_enabled(p_enabled boolean)
returns void
language sql volatile security definer set search_path = '' as $$
  select public.set_wheel_visibility(case when p_enabled then 'active' else 'off' end);
$$;

commit;
