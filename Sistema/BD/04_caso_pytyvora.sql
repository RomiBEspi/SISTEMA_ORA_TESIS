-- =====================================================================
-- AGUATERA - Archivo 04: datos del caso de estudio
-- Prestadora Pytyvora (comision vecinal, permisionaria), la empresa
-- Plataforma, el usuario del sistema, la tarifa pendiente de aprobacion,
-- los documentos, las plantillas de notificacion y los dispositivos de
-- demostracion.
-- Ejecutar despues del archivo 03.
--
-- ATENCION:
--  * La tarifa queda PENDIENTE_APROBACION: falta el numero de resolucion
--    del ERSSAN. El monto de 20.000 Gs sale de la entrevista con los
--    administradores de Pytyvora.
--  * Los dispositivos son de demostracion y la clave LoRa es de prueba.
--    No usar en produccion.
-- =====================================================================

set sqlblanklines on
set define off
whenever sqlerror exit failure rollback

-- Empresas (Pytyvora primero: queda con ID_EMPRESA = 1)
insert into empresa (nombre, id_tipo_prestadora, id_regimen, direccion)
select 'Pytyvora', t.id_tipo_prestadora, r.id_regimen, 'Barrio San Cayetano, San Rafael, Luque'
from tipo_prestadora t, regimen_prestacion r
where t.codigo = 'CV' and r.codigo = 'PERMISIONARIO';

-- Plataforma: representa a la plataforma misma (ES_SISTEMA = 'S').
-- Tipo y regimen son valores de relleno porque son obligatorios.
insert into empresa (nombre, id_tipo_prestadora, id_regimen, es_sistema)
select 'Plataforma', t.id_tipo_prestadora, r.id_regimen, 'S'
from tipo_prestadora t, regimen_prestacion r
where t.codigo = 'OTROS' and r.codigo = 'PERMISIONARIO';

-- Usuario del sistema: ejecuta los procesos automaticos y no puede iniciar sesion
insert into persona (id_empresa, nombre, apellido, cedula)
select id_empresa, 'Proceso', 'Sistema', '0' from empresa where es_sistema = 'S';

insert into usuario (id_empresa, id_persona, nombre_usuario, clave_hash, estado)
select p.id_empresa, p.id_persona, 'proceso_sistema', 'SIN_ACCESO', 'ACTIVO'
from persona p
where p.cedula = '0'
  and p.id_empresa = (select id_empresa from empresa where es_sistema = 'S');

-- Plan inicial de Pytyvora: Basico (sin medidores)
insert into suscripcion (id_empresa, id_plan, id_usuario, motivo)
select e.id_empresa, p.id_plan, u.id_usuario, 'Alta inicial'
from empresa e, plan_servicio p, usuario u
where e.nombre = 'Pytyvora' and p.codigo = 'BASICO' and u.nombre_usuario = 'proceso_sistema';

-- Tarifa de Pytyvora (pendiente de aprobacion)
insert into tarifa (id_empresa, id_usuario, consumo_base_m3, fecha_vigencia_desde, observacion)
select e.id_empresa, u.id_usuario, 15, trunc(sysdate),
       'Monto informado por los administradores de Pytyvora (entrevista). Falta el numero de resolucion del ERSSAN.'
from empresa e, usuario u
where e.nombre = 'Pytyvora' and u.nombre_usuario = 'proceso_sistema';

insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
select t.id_tarifa, c.id_tipo_cargo, t.id_empresa, 20000
from tarifa t, tipo_cargo c, empresa e
where e.nombre = 'Pytyvora' and t.id_empresa = e.id_empresa and c.codigo = 'CARGO_FIJO';

-- Documentos que pide Pytyvora a un usuario nuevo
insert into tipo_documento (id_empresa, codigo, nombre)
select id_empresa, 'CEDULA', 'Fotocopia de cédula de identidad' from empresa where nombre = 'Pytyvora';
insert into tipo_documento (id_empresa, codigo, nombre)
select id_empresa, 'PAGO_ANDE', 'Último pago del servicio de electricidad (ANDE)' from empresa where nombre = 'Pytyvora';
insert into tipo_documento (id_empresa, codigo, nombre)
select id_empresa, 'CONTRATO', 'Contrato de la prestadora firmado' from empresa where nombre = 'Pytyvora';

-- Dispositivos de demostracion (clave LoRa de prueba)
insert into dispositivo (id_empresa, id_tipo_dispositivo, modelo, numero_serie)
select e.id_empresa, t.id_tipo_dispositivo, 'Raspberry Pi 5 8GB', 'SN-RPI-001'
from empresa e, tipo_dispositivo t where e.nombre = 'Pytyvora' and t.codigo = 'PASARELA';
insert into dispositivo (id_empresa, id_tipo_dispositivo, modelo, numero_serie, id_lora, clave_lora)
select e.id_empresa, t.id_tipo_dispositivo, 'Heltec WiFi LoRa 32 V3', 'SN-LORA-001', 'LORA-0001', 'CLAVE_DE_PRUEBA'
from empresa e, tipo_dispositivo t where e.nombre = 'Pytyvora' and t.codigo = 'LORA';
insert into dispositivo (id_empresa, id_tipo_dispositivo, modelo, numero_serie)
select e.id_empresa, t.id_tipo_dispositivo, 'YF-S201', 'SN-CAUD-001'
from empresa e, tipo_dispositivo t where e.nombre = 'Pytyvora' and t.codigo = 'CAUDALIMETRO';
insert into dispositivo (id_empresa, id_tipo_dispositivo, modelo, numero_serie)
select e.id_empresa, t.id_tipo_dispositivo, 'Electroválvula 12V', 'SN-VALV-001'
from empresa e, tipo_dispositivo t where e.nombre = 'Pytyvora' and t.codigo = 'ELECTROVALVULA';
insert into dispositivo (id_empresa, id_tipo_dispositivo, modelo, numero_serie)
select e.id_empresa, t.id_tipo_dispositivo, 'Heltec WiFi LoRa 32 V3 (USB)', 'SN-RECEP-001'
from empresa e, tipo_dispositivo t where e.nombre = 'Pytyvora' and t.codigo = 'RECEPTOR_LORA';

commit;

-- ---------------------------------------------------------------------
-- Plantillas de notificacion de Pytyvora (3 canales por tipo = 24)
-- Marcadores: {{nombre}} {{empresa}} {{numero}} {{periodo}} {{monto}}
-- {{saldo}} {{vencimiento}} {{dias_mora}} {{fecha_corte}} {{fecha}}
-- {{usuario}} {{motivo}} {{contacto}}
-- ---------------------------------------------------------------------

insert into plantilla_notificacion (id_empresa, id_tipo_notificacion, canal, asunto, cuerpo)
select e.id_empresa, t.id_tipo_notificacion, v.canal, v.asunto, v.cuerpo
from empresa e, tipo_notificacion t,
     (select 'CORREO' as canal, 'Comprobante {{numero}} - {{periodo}}' as asunto,
             'Estimado/a {{nombre}}: se emitio su comprobante {{numero}} del periodo {{periodo}} por {{monto}} Gs. Vence el {{vencimiento}}. Puede consultarlo y pagarlo desde la plataforma. {{empresa}}.' as cuerpo from dual
      union all
      select 'WHATSAPP', null, 'Hola {{nombre}}, {{empresa}} le informa que su comprobante {{numero}} ({{periodo}}) es de {{monto}} Gs. y vence el {{vencimiento}}.' from dual
      union all
      select 'SMS', null, '{{empresa}}: comprobante {{numero}} por {{monto}} Gs. Vence {{vencimiento}}.' from dual) v
where e.nombre = 'Pytyvora' and t.codigo = 'COMPROBANTE_EMITIDO';

insert into plantilla_notificacion (id_empresa, id_tipo_notificacion, canal, asunto, cuerpo)
select e.id_empresa, t.id_tipo_notificacion, v.canal, v.asunto, v.cuerpo
from empresa e, tipo_notificacion t,
     (select 'CORREO' as canal, 'Pago recibido - comprobante {{numero}}' as asunto,
             'Estimado/a {{nombre}}: registramos su pago de {{monto}} Gs. para el comprobante {{numero}}. Saldo pendiente: {{saldo}} Gs. Gracias. {{empresa}}.' as cuerpo from dual
      union all
      select 'WHATSAPP', null, 'Hola {{nombre}}, recibimos su pago de {{monto}} Gs. del comprobante {{numero}}. Saldo: {{saldo}} Gs. Gracias, {{empresa}}.' from dual
      union all
      select 'SMS', null, '{{empresa}}: pago de {{monto}} Gs. recibido (comp. {{numero}}). Saldo {{saldo}} Gs.' from dual) v
where e.nombre = 'Pytyvora' and t.codigo = 'PAGO_RECIBIDO';

insert into plantilla_notificacion (id_empresa, id_tipo_notificacion, canal, asunto, cuerpo)
select e.id_empresa, t.id_tipo_notificacion, v.canal, v.asunto, v.cuerpo
from empresa e, tipo_notificacion t,
     (select 'CORREO' as canal, 'Aviso de deuda pendiente' as asunto,
             'Estimado/a {{nombre}}: su comprobante {{numero}} esta vencido desde el {{vencimiento}}. Deuda actual: {{saldo}} Gs. ({{dias_mora}} dias de mora). Le pedimos regularizar su situacion para evitar la suspension del servicio. Consultas: {{contacto}}.' as cuerpo from dual
      union all
      select 'WHATSAPP', null, 'Hola {{nombre}}, tiene una deuda de {{saldo}} Gs. con {{empresa}} ({{dias_mora}} dias de mora). Por favor regularice su pago. Consultas: {{contacto}}.' from dual
      union all
      select 'SMS', null, '{{empresa}}: deuda de {{saldo}} Gs. con {{dias_mora}} dias de mora. Regularice su pago. {{contacto}}' from dual) v
where e.nombre = 'Pytyvora' and t.codigo = 'DEUDA_ACUMULADA';

insert into plantilla_notificacion (id_empresa, id_tipo_notificacion, canal, asunto, cuerpo)
select e.id_empresa, t.id_tipo_notificacion, v.canal, v.asunto, v.cuerpo
from empresa e, tipo_notificacion t,
     (select 'CORREO' as canal, 'AVISO PREVIO DE CORTE DEL SERVICIO' as asunto,
             'Estimado/a {{nombre}}: su deuda con {{empresa}} es de {{saldo}} Gs. y supera los {{dias_mora}} dias de mora. Si no regulariza su pago, el servicio sera cortado a partir del {{fecha_corte}}. Puede pagar desde la plataforma o en la prestadora. Si ya pago, comuniquese con {{contacto}}.' as cuerpo from dual
      union all
      select 'WHATSAPP', null, 'Aviso previo de corte: {{nombre}}, su deuda es de {{saldo}} Gs. ({{dias_mora}} dias de mora). El servicio sera cortado a partir del {{fecha_corte}} si no regulariza su pago. Si ya pago, contacte a {{contacto}}. {{empresa}}' from dual
      union all
      select 'SMS', null, '{{empresa}}: AVISO DE CORTE. Deuda {{saldo}} Gs. Corte desde {{fecha_corte}} si no paga. Consultas {{contacto}}' from dual) v
where e.nombre = 'Pytyvora' and t.codigo = 'AVISO_CORTE';

insert into plantilla_notificacion (id_empresa, id_tipo_notificacion, canal, asunto, cuerpo)
select e.id_empresa, t.id_tipo_notificacion, v.canal, v.asunto, v.cuerpo
from empresa e, tipo_notificacion t,
     (select 'CORREO' as canal, 'Servicio cortado' as asunto,
             'Estimado/a {{nombre}}: por falta de pago, el servicio fue cortado el {{fecha_corte}}. Se reactivara cuando se registre el pago de su deuda ({{saldo}} Gs.). Consultas: {{contacto}}.' as cuerpo from dual
      union all
      select 'WHATSAPP', null, '{{nombre}}, su servicio de {{empresa}} fue cortado por deuda ({{saldo}} Gs.). Se reactivara al registrarse el pago. Consultas: {{contacto}}.' from dual
      union all
      select 'SMS', null, '{{empresa}}: servicio cortado por deuda de {{saldo}} Gs. Se reactiva al pagar. {{contacto}}' from dual) v
where e.nombre = 'Pytyvora' and t.codigo = 'CORTE';

insert into plantilla_notificacion (id_empresa, id_tipo_notificacion, canal, asunto, cuerpo)
select e.id_empresa, t.id_tipo_notificacion, v.canal, v.asunto, v.cuerpo
from empresa e, tipo_notificacion t,
     (select 'CORREO' as canal, 'Servicio reactivado' as asunto,
             'Estimado/a {{nombre}}: registramos su pago y su servicio fue reactivado el {{fecha}}. Gracias. {{empresa}}.' as cuerpo from dual
      union all
      select 'WHATSAPP', null, 'Hola {{nombre}}, su servicio de {{empresa}} fue reactivado. Gracias por regularizar su pago.' from dual
      union all
      select 'SMS', null, '{{empresa}}: su servicio fue reactivado. Gracias por su pago.' from dual) v
where e.nombre = 'Pytyvora' and t.codigo = 'REACTIVACION';

insert into plantilla_notificacion (id_empresa, id_tipo_notificacion, canal, asunto, cuerpo)
select e.id_empresa, t.id_tipo_notificacion, v.canal, v.asunto, v.cuerpo
from empresa e, tipo_notificacion t,
     (select 'CORREO' as canal, 'Cuenta aprobada' as asunto,
             'Estimado/a {{nombre}}: su cuenta en {{empresa}} fue aprobada. Ya puede ingresar con su usuario {{usuario}} y la contrasena que definio al registrarse.' as cuerpo from dual
      union all
      select 'WHATSAPP', null, 'Hola {{nombre}}, su cuenta en {{empresa}} fue aprobada. Ya puede ingresar con su usuario {{usuario}}.' from dual
      union all
      select 'SMS', null, '{{empresa}}: su cuenta fue aprobada. Usuario: {{usuario}}.' from dual) v
where e.nombre = 'Pytyvora' and t.codigo = 'CUENTA_APROBADA';

insert into plantilla_notificacion (id_empresa, id_tipo_notificacion, canal, asunto, cuerpo)
select e.id_empresa, t.id_tipo_notificacion, v.canal, v.asunto, v.cuerpo
from empresa e, tipo_notificacion t,
     (select 'CORREO' as canal, 'Solicitud de cuenta no aprobada' as asunto,
             'Estimado/a {{nombre}}: su solicitud en {{empresa}} no fue aprobada. Motivo: {{motivo}}. Puede corregir su documentacion y volver a presentarla. Consultas: {{contacto}}.' as cuerpo from dual
      union all
      select 'WHATSAPP', null, 'Hola {{nombre}}, su solicitud en {{empresa}} no fue aprobada. Motivo: {{motivo}}. Consultas: {{contacto}}.' from dual
      union all
      select 'SMS', null, '{{empresa}}: solicitud no aprobada. Motivo: {{motivo}}. Consultas {{contacto}}' from dual) v
where e.nombre = 'Pytyvora' and t.codigo = 'CUENTA_RECHAZADA';

-- Tasa retributiva del ERSSAN: 2 % para prestadoras con mas de 200 conexiones activas.
-- Pytyvora tiene menos, por lo que hoy no la aplica. Confirmar vigencia y umbral con el ERSSAN.
insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje,
                              resolucion_erssan, fecha_vigencia_desde, id_usuario, observacion)
select r.id_regimen, t.id_tipo_prestadora, 200, 2, 'Res. ERSSAN N.o 3/2009', date '2010-01-01', u.id_usuario,
       'Ultima fijacion hallada (2 %). Umbral de 200 conexiones segun practica del ERSSAN; confirmar vigencia y umbral con el ERSSAN.'
from regimen_prestacion r cross join tipo_prestadora t cross join usuario u
where u.nombre_usuario = 'proceso_sistema';

-- Calendario de feriados (dias no laborables: se excluyen del conteo de dias habiles, lunes a viernes).
-- Carga la plataforma. Los movibles de 2027 quedan como no confirmados hasta contrastarlos con el calendario oficial.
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

prompt 04_caso_pytyvora.sql terminado
