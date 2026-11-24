-- 13A-1: unidades MINUTOS y HORAS y tres parametros para el monitoreo de los nodos
alter table parametro drop constraint ck_parametro_unidad;
alter table parametro add constraint ck_parametro_unidad
  check (unidad in ('DIAS','PORCENTAJE','GUARANIES','CUOTAS','MINUTOS','HORAS'));

insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('MINUTOS_SIN_COMUNICACION', 'Minutos sin comunicacion del nodo',
        'Minutos sin recibir lecturas de un nodo activo para considerarlo sin comunicacion y generar la alerta.',
        'MINUTOS', 120, 15, 1440);
insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('HORAS_CONSUMO_CERO', 'Horas con consumo cero',
        'Horas seguidas sin consumo en un nodo que si comunica, para generar la alerta de consumo cero anormal.',
        'HORAS', 48, 1, 720);
insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('MINUTOS_CONFIRMACION_ORDEN', 'Minutos para confirmar una orden',
        'Minutos que una orden al nodo puede esperar sin confirmarse antes de darse por fallida o expirada.',
        'MINUTOS', 30, 5, 1440);
commit;

begin
  for r in (select object_type, object_name from user_objects
             where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','PROCEDURE','VIEW')) loop
    execute immediate 'alter ' || r.object_type || ' ' || r.object_name || ' compile';
  end loop;
end;
/
