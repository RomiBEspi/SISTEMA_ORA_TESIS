alter table feriado add (
  fuente      varchar2(200) not null,
  confirmado  varchar2(1) default 'S' not null
              constraint ck_feriado_conf check (confirmado in ('S','N')));

alter table intimacion drop constraint ck_intim_plazo_tipo;
alter table intimacion add constraint ck_intim_plazo_tipo check (plazo_tipo = 'HABILES');

create or replace function fn_fecha_limite(p_fecha_base date, p_dias number, p_tipo varchar2)
return date
is
  v_fecha     date;
  v_resta     number := p_dias;
  v_dia       varchar2(3);
  v_feriados  number;
  v_anio      number := 0;
  v_cargado   number;
begin
  if p_fecha_base is null or p_dias is null then
    return null;
  end if;
  v_fecha := trunc(p_fecha_base);

  if p_tipo = 'CORRIDOS' then
    return v_fecha + p_dias;
  end if;

  while v_resta > 0 loop
    v_fecha := v_fecha + 1;

    if extract(year from v_fecha) <> v_anio then
      v_anio := extract(year from v_fecha);
      select count(*) into v_cargado from feriado
       where fecha >= trunc(v_fecha, 'YYYY') and fecha < add_months(trunc(v_fecha, 'YYYY'), 12);
      if v_cargado = 0 then
        raise_application_error(-20062,
          'Falta cargar el calendario de feriados del ano ' || v_anio);
      end if;
    end if;

    v_dia := to_char(v_fecha, 'DY', 'NLS_DATE_LANGUAGE=ENGLISH');
    select count(*) into v_feriados from feriado where fecha = v_fecha;
    if v_dia not in ('SAT','SUN') and v_feriados = 0 then
      v_resta := v_resta - 1;
    end if;
  end loop;
  return v_fecha;
end;
/

insert into feriado (fecha, descripcion, id_usuario, fuente, confirmado)
select v.fecha, v.descripcion, u.id_usuario, v.fuente, v.confirmado
from (
  select date '2026-12-08' as fecha, 'Virgen de Caacupe' as descripcion, 'Ley 7544/2025' as fuente, 'S' as confirmado from dual
  union all select date '2026-12-25', 'Navidad', 'Ley 7544/2025', 'S' from dual
  union all select date '2027-01-01', 'Ano Nuevo', 'Ley 7544/2025', 'S' from dual
  union all select date '2027-03-25', 'Jueves Santo', 'Ley 7544/2025', 'S' from dual
  union all select date '2027-03-26', 'Viernes Santo', 'Ley 7544/2025', 'S' from dual
  union all select date '2027-05-01', 'Dia del Trabajador', 'Ley 7544/2025', 'S' from dual
  union all select date '2027-05-14', 'Independencia Nacional (primer dia)', 'Ley 7544/2025', 'S' from dual
  union all select date '2027-05-15', 'Independencia Nacional (segundo dia)', 'Ley 7544/2025', 'S' from dual
  union all select date '2027-08-15', 'Fundacion de Asuncion', 'Ley 7544/2025', 'S' from dual
  union all select date '2027-12-08', 'Virgen de Caacupe', 'Ley 7544/2025', 'S' from dual
  union all select date '2027-12-25', 'Navidad', 'Ley 7544/2025', 'S' from dual
  union all select date '2027-03-01', 'Dia de los Heroes', 'Movible: confirmar con el calendario oficial', 'N' from dual
  union all select date '2027-06-12', 'Paz del Chaco', 'Movible: confirmar con el calendario oficial', 'N' from dual
  union all select date '2027-06-14', 'Paz del Chaco (posible traslado)', 'Movible: confirmar con el calendario oficial', 'N' from dual
  union all select date '2027-06-20', 'Jura de la Constitucion', 'Movible: confirmar con el calendario oficial', 'N' from dual
  union all select date '2027-06-21', 'Jura de la Constitucion (posible traslado)', 'Movible: confirmar con el calendario oficial', 'N' from dual
  union all select date '2027-09-27', 'Batalla de Boqueron (posible traslado)', 'Movible: confirmar con el calendario oficial', 'N' from dual
  union all select date '2027-09-29', 'Batalla de Boqueron', 'Movible: confirmar con el calendario oficial', 'N' from dual
) v
cross join usuario u
where u.nombre_usuario = 'proceso_sistema';
commit;
