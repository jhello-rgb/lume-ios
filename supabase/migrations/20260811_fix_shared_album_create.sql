-- Autorise le proprietaire a relire la ligne retournee pendant la creation.
-- Le membre owner est ajoute par un AFTER INSERT trigger, donc la policy ne
-- doit pas dependre uniquement de cette ligne pendant le RETURNING PostgREST.
drop policy if exists "lume albums readable by members"
on public.lume_shared_albums;

create policy "lume albums readable by members"
on public.lume_shared_albums for select to authenticated
using (
  owner_id = auth.uid()
  or public.lume_is_album_member(id)
);
