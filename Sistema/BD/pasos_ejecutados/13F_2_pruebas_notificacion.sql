-- 13F-2: pruebas funcionales de PKG_NOTIFICACION. Todo se deshace al final con rollback.
set serveroutput on size unlimited
set verify off

declare
  v_id_empresa             number;
  v_id_usuario_sistema     number;
  v_id_regimen             number;
  v_id_tipo_prestadora     number;
  v_id_persona_completa    number;
  v_id_persona_sin_correo  number;
  v_id_persona_sin_datos   number;
  v_id_tarifa              number;
  v_id_conexion_completa   number;
  v_id_conexion_sin_correo number;
  v_id_conexion_sin_datos  number;
  v_id_comprobante         number;
  v_id_comprobante_sin_correo number;
  v_id_comprobante_sin_datos  number;
  v_id_notificacion        number;
  v_id_notificacion_repetida number;
  v_id_pago                number;
  v_id_pago_pasarela       number;
  v_id_evento_mora         number;
  v_id_evento_aviso        number;
  v_id_envio               number;
  v_aplicado_gs            number;
  v_saldo_a_favor_gs       number;
  v_comprobantes_vencidos  number;
  v_eventos_mora           number;
  v_conexiones_en_mora     number;
  v_avisos                 number;
  v_creadas                number;
  v_reencolados            number;
  v_codigo_error           number;
  v_cantidad               number;
  v_texto                  varchar2(2000);
  v_valores                pkg_notificacion.t_valores;
  v_pruebas_total          number := 0;
  v_pruebas_correctas      number := 0;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    v_pruebas_total := v_pruebas_total + 1;
    if p_condicion then
      v_pruebas_correctas := v_pruebas_correctas + 1;
      dbms_output.put_line('OK     ' || p_nombre);
    else
      dbms_output.put_line('FALLO  ' || p_nombre || ' -> ' || p_detalle);
    end if;
  end;

  function mensaje_de(p_id_notificacion number, p_canal varchar2) return varchar2 is
    v_mensaje notificacion_envio.mensaje%type;
  begin
    select mensaje into v_mensaje from notificacion_envio where id_notificacion = p_id_notificacion and canal = p_canal;
    return v_mensaje;
  end;

  function estado_envio(p_id_notificacion number, p_canal varchar2) return varchar2 is
    v_estado notificacion_envio.estado%type;
  begin
    select estado into v_estado from notificacion_envio where id_notificacion = p_id_notificacion and canal = p_canal;
    return v_estado;
  end;

  function estado_envio_por_id(p_id_envio number) return varchar2 is
    v_estado notificacion_envio.estado%type;
  begin
    select estado into v_estado from notificacion_envio where id_envio = p_id_envio;
    return v_estado;
  end;
begin
  select id_empresa, id_regimen, id_tipo_prestadora
    into v_id_empresa, v_id_regimen, v_id_tipo_prestadora from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario_sistema from usuario where nombre_usuario = 'proceso_sistema';

  insert into tarifa (id_empresa, id_usuario, consumo_base_m3, consumo_presunto_m3, fecha_vigencia_desde, observacion)
    values (v_id_empresa, v_id_usuario_sistema, 15, 15, date '2026-01-01', 'Prueba 13F');
  select max(id_tarifa) into v_id_tarifa from tarifa where id_empresa = v_id_empresa and observacion = 'Prueba 13F';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_id_tarifa, id_tipo_cargo, v_id_empresa, 20000 from tipo_cargo where codigo = 'CARGO_FIJO';
  update tarifa set estado = 'VIGENTE', resolucion_erssan = 'RES-PRUEBA-13F', fecha_aprobacion = sysdate
   where id_tarifa = v_id_tarifa;
  insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje,
                                resolucion_erssan, fecha_vigencia_desde, id_usuario, observacion)
    values (v_id_regimen, v_id_tipo_prestadora, 0, 1.5, 'RES-PRUEBA-13F', date '2026-01-01', v_id_usuario_sistema, 'Prueba 13F');

  -- Tres personas: con correo y telefono, solo con telefono, y sin ningun dato de contacto
  insert into persona (id_empresa, nombre, apellido, cedula, telefono, email)
    values (v_id_empresa, 'Ana', 'Completa13F', '9999941', '0981111111', 'ana13f@example.com');
  insert into persona (id_empresa, nombre, apellido, cedula, telefono)
    values (v_id_empresa, 'Beto', 'SinCorreo13F', '9999942', '0982222222');
  insert into persona (id_empresa, nombre, apellido, cedula)
    values (v_id_empresa, 'Carla', 'SinDatos13F', '9999943');
  select id_persona into v_id_persona_completa   from persona where id_empresa = v_id_empresa and cedula = '9999941';
  select id_persona into v_id_persona_sin_correo from persona where id_empresa = v_id_empresa and cedula = '9999942';
  select id_persona into v_id_persona_sin_datos  from persona where id_empresa = v_id_empresa and cedula = '9999943';

  insert into conexion (id_empresa, id_persona, codigo, direccion) values (v_id_empresa, v_id_persona_completa, 'CON-13F-A', 'Prueba 13F');
  insert into conexion (id_empresa, id_persona, codigo, direccion) values (v_id_empresa, v_id_persona_sin_correo, 'CON-13F-B', 'Prueba 13F');
  insert into conexion (id_empresa, id_persona, codigo, direccion) values (v_id_empresa, v_id_persona_sin_datos, 'CON-13F-C', 'Prueba 13F');
  select id_conexion into v_id_conexion_completa   from conexion where id_empresa = v_id_empresa and codigo = 'CON-13F-A';
  select id_conexion into v_id_conexion_sin_correo from conexion where id_empresa = v_id_empresa and codigo = 'CON-13F-B';
  select id_conexion into v_id_conexion_sin_datos  from conexion where id_empresa = v_id_empresa and codigo = 'CON-13F-C';
  update conexion set estado = 'ACTIVA', fecha_creacion = date '2026-01-01'
   where id_conexion in (v_id_conexion_completa, v_id_conexion_sin_correo, v_id_conexion_sin_datos);

  v_id_comprobante            := pkg_facturacion.emitir_comprobante(v_id_conexion_completa,   date '2026-01-01', timestamp '2026-02-02 09:00:00');
  v_id_comprobante_sin_correo := pkg_facturacion.emitir_comprobante(v_id_conexion_sin_correo, date '2026-01-01', timestamp '2026-02-02 09:00:00');
  v_id_comprobante_sin_datos  := pkg_facturacion.emitir_comprobante(v_id_conexion_sin_datos,  date '2026-01-01', timestamp '2026-02-02 09:00:00');

  -- N1..N4 comprobante emitido a una persona con correo y telefono
  v_id_notificacion := pkg_notificacion.notificar_comprobante(v_id_comprobante);
  select count(*) into v_cantidad from notificacion_envio where id_notificacion = v_id_notificacion;
  verificar('N1 el comprobante genera una notificacion con 2 envios (correo y WhatsApp, sin SMS)',
            v_cantidad = 2 and estado_envio(v_id_notificacion, 'CORREO') = 'PENDIENTE'
            and estado_envio(v_id_notificacion, 'WHATSAPP') = 'PENDIENTE',
            'envios=' || v_cantidad);

  v_texto := mensaje_de(v_id_notificacion, 'CORREO');
  verificar('N2 el correo lleva el asunto en la primera linea y el monto con puntos (20.000)',
            substr(v_texto, 1, instr(v_texto, chr(10)) - 1) like 'Comprobante C2026%01/2026'
            and instr(v_texto, '20.000') > 0 and instr(v_texto, 'Pytyvora') > 0,
            replace(v_texto, chr(10), ' | '));

  select max(case canal when 'CORREO' then destino end) || '/' || max(case canal when 'WHATSAPP' then destino end)
    into v_texto from notificacion_envio where id_notificacion = v_id_notificacion;
  verificar('N3 los destinos son el correo y el telefono de la persona', v_texto = 'ana13f@example.com/0981111111', v_texto);

  v_id_notificacion_repetida := pkg_notificacion.notificar_comprobante(v_id_comprobante);
  select count(*) into v_cantidad from notificacion
   where entidad_origen = 'COMPROBANTE' and id_origen = v_id_comprobante;
  verificar('N4 notificar dos veces el mismo comprobante no duplica',
            v_id_notificacion_repetida = v_id_notificacion and v_cantidad = 1,
            'id1=' || v_id_notificacion || ' id2=' || v_id_notificacion_repetida || ' filas=' || v_cantidad);

  -- N5..N6 personas sin datos de contacto
  v_id_notificacion := pkg_notificacion.notificar_comprobante(v_id_comprobante_sin_correo);
  verificar('N5 sin correo: el envio por correo queda OMITIDO y el de WhatsApp PENDIENTE',
            estado_envio(v_id_notificacion, 'CORREO') = 'OMITIDO' and estado_envio(v_id_notificacion, 'WHATSAPP') = 'PENDIENTE',
            estado_envio(v_id_notificacion, 'CORREO') || '/' || estado_envio(v_id_notificacion, 'WHATSAPP'));
  v_id_notificacion := pkg_notificacion.notificar_comprobante(v_id_comprobante_sin_datos);
  verificar('N6 sin ningun dato de contacto: los dos envios quedan OMITIDO',
            estado_envio(v_id_notificacion, 'CORREO') = 'OMITIDO' and estado_envio(v_id_notificacion, 'WHATSAPP') = 'OMITIDO',
            estado_envio(v_id_notificacion, 'CORREO') || '/' || estado_envio(v_id_notificacion, 'WHATSAPP'));

  -- N7..N8 pago recibido
  v_id_pago := pkg_pagos.registrar_pago(v_id_conexion_completa, 20000);
  pkg_pagos.imputar_pago(v_id_pago, v_aplicado_gs, v_saldo_a_favor_gs);
  v_id_notificacion := pkg_notificacion.notificar_pago(v_id_pago);
  v_texto := mensaje_de(v_id_notificacion, 'WHATSAPP');
  verificar('N7 el pago informa el monto (20.000), el comprobante y el saldo (0)',
            instr(v_texto, '20.000') > 0 and instr(v_texto, 'C2026') > 0 and instr(v_texto, 'Saldo: 0 Gs') > 0, v_texto);

  v_id_pago_pasarela := pkg_pagos.registrar_pago(v_id_conexion_completa, 5000, 'PASARELA', 'PSR-13F-1');
  v_codigo_error := 0;
  begin
    v_id_notificacion := pkg_notificacion.notificar_pago(v_id_pago_pasarela);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('N8 un pago todavia pendiente no se notifica: ORA-20120', v_codigo_error = -20120, 'codigo=' || v_codigo_error);

  -- N9..N10 validaciones de crear
  v_codigo_error := 0;
  begin
    v_id_notificacion := pkg_notificacion.crear(v_id_empresa, v_id_persona_completa, 'NO_EXISTE', 'USUARIO', 1, v_valores);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('N9 un tipo de notificacion inexistente se rechaza con ORA-20120', v_codigo_error = -20120, 'codigo=' || v_codigo_error);

  v_codigo_error := 0;
  begin
    v_id_notificacion := pkg_notificacion.crear(v_id_empresa, -1, 'CUENTA_APROBADA', 'USUARIO', 1, v_valores);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('N10 una persona inexistente se rechaza con ORA-20120', v_codigo_error = -20120, 'codigo=' || v_codigo_error);

  -- N11 cuenta aprobada con marcadores enviados por quien llama; {{motivo}} no se usa y no debe quedar en el texto
  v_valores('usuario') := 'ana.completa';
  v_id_notificacion := pkg_notificacion.crear(v_id_empresa, v_id_persona_completa, 'CUENTA_APROBADA', 'USUARIO', 999001, v_valores);
  v_texto := mensaje_de(v_id_notificacion, 'WHATSAPP');
  verificar('N11 los valores enviados se reemplazan en el texto (usuario) y la prestadora se completa sola',
            instr(v_texto, 'ana.completa') > 0 and instr(v_texto, 'Pytyvora') > 0 and instr(v_texto, 'Ana') > 0, v_texto);

  -- N12..N14 eventos de mora y aviso de corte
  pkg_mora.actualizar_mora(v_id_empresa, v_comprobantes_vencidos, v_eventos_mora, v_conexiones_en_mora);
  pkg_mora.generar_avisos_corte(v_id_empresa, v_avisos);
  select id_evento into v_id_evento_mora from evento_servicio
   where id_conexion = v_id_conexion_sin_correo and tipo = 'MORA' and estado = 'EJECUTADO';
  select id_evento into v_id_evento_aviso from evento_servicio
   where id_conexion = v_id_conexion_sin_correo and tipo = 'AVISO_CORTE' and estado = 'EJECUTADO';

  v_id_notificacion := pkg_notificacion.notificar_evento(v_id_evento_mora);
  v_texto := mensaje_de(v_id_notificacion, 'WHATSAPP');
  verificar('N12 la mora genera el aviso de deuda con la deuda (20.000) y los dias de mora',
            instr(v_texto, '20.000') > 0 and regexp_like(v_texto, '[0-9]+ dias de mora'), v_texto);

  v_id_notificacion := pkg_notificacion.notificar_evento(v_id_evento_aviso);
  v_texto := mensaje_de(v_id_notificacion, 'WHATSAPP');
  verificar('N13 el aviso de corte informa la deuda y una fecha de corte con formato dd/mm/aaaa',
            instr(v_texto, '20.000') > 0 and regexp_like(v_texto, '[0-9]{2}/[0-9]{2}/[0-9]{4}'), v_texto);

  verificar('N14 repetir la notificacion del mismo evento devuelve la misma notificacion',
            pkg_notificacion.notificar_evento(v_id_evento_aviso) = v_id_notificacion,
            'id=' || v_id_notificacion);

  -- N15 ningun mensaje generado deja marcadores {{...}} sin reemplazar
  select count(*) into v_cantidad from notificacion_envio e
    join notificacion n on n.id_notificacion = e.id_notificacion
   where n.id_empresa = v_id_empresa and e.mensaje like '%{{%';
  verificar('N15 ningun mensaje queda con marcadores sin reemplazar', v_cantidad = 0, 'con marcadores=' || v_cantidad);

  -- N16..N17 barrido
  pkg_notificacion.generar_pendientes(v_id_empresa, 400, v_creadas);
  verificar('N16 el barrido crea las notificaciones que faltan (los eventos de las otras conexiones)', v_creadas >= 1, 'creadas=' || v_creadas);
  pkg_notificacion.generar_pendientes(v_id_empresa, 400, v_creadas);
  verificar('N17 repetir el barrido no crea nada', v_creadas = 0, 'creadas=' || v_creadas);

  -- N18..N23 estados del envio
  select e.id_envio into v_id_envio from notificacion_envio e
    join notificacion n on n.id_notificacion = e.id_notificacion
   where n.entidad_origen = 'COMPROBANTE' and n.id_origen = v_id_comprobante and e.canal = 'WHATSAPP';
  pkg_notificacion.marcar_envio(v_id_envio, 'ENVIADO', 'WA-123');
  select estado || '/' || intentos || '/' || id_proveedor || '/' || case when fecha_envio is not null then 'fecha' end
    into v_texto from notificacion_envio where id_envio = v_id_envio;
  verificar('N18 el envio pasa a ENVIADO con 1 intento, proveedor y fecha', v_texto = 'ENVIADO/1/WA-123/fecha', v_texto);

  pkg_notificacion.marcar_envio(v_id_envio, 'ENTREGADO');
  select estado || '/' || intentos || '/' || case when fecha_entrega is not null then 'fecha' end
    into v_texto from notificacion_envio where id_envio = v_id_envio;
  verificar('N19 despues pasa a ENTREGADO sin sumar intentos', v_texto = 'ENTREGADO/1/fecha', v_texto);

  v_codigo_error := 0;
  begin
    pkg_notificacion.marcar_envio(v_id_envio, 'FALLIDO', null, 'Ya estaba entregado');
  exception when others then v_codigo_error := sqlcode; end;
  verificar('N20 un envio ENTREGADO ya no cambia: ORA-20121', v_codigo_error = -20121, 'codigo=' || v_codigo_error);

  select e.id_envio into v_id_envio from notificacion_envio e
    join notificacion n on n.id_notificacion = e.id_notificacion
   where n.entidad_origen = 'COMPROBANTE' and n.id_origen = v_id_comprobante and e.canal = 'CORREO';
  v_codigo_error := 0;
  begin
    pkg_notificacion.marcar_envio(v_id_envio, 'FALLIDO', null, '   ');
  exception when others then v_codigo_error := sqlcode; end;
  verificar('N21 marcar FALLIDO sin motivo se rechaza con ORA-20121', v_codigo_error = -20121, 'codigo=' || v_codigo_error);

  v_codigo_error := 0;
  begin
    pkg_notificacion.marcar_envio(v_id_envio, 'PENDIENTE');
  exception when others then v_codigo_error := sqlcode; end;
  verificar('N22 un estado de envio no permitido se rechaza con ORA-20121', v_codigo_error = -20121, 'codigo=' || v_codigo_error);

  -- N23..N24 reintentos: tres fallos y no se vuelve a encolar
  for v_vuelta in 1 .. 3 loop
    pkg_notificacion.marcar_envio(v_id_envio, 'FALLIDO', null, 'Servidor de correo no responde');
    pkg_notificacion.reintentar_fallidos(v_id_empresa, 3, v_reencolados);
    if v_vuelta = 1 then
      verificar('N23 un envio fallido con menos de 3 intentos vuelve a la cola', estado_envio_por_id(v_id_envio) = 'PENDIENTE',
                estado_envio_por_id(v_id_envio));
    end if;
  end loop;
  verificar('N24 al tercer fallo el envio queda FALLIDO y ya no se reencola',
            estado_envio_por_id(v_id_envio) = 'FALLIDO', estado_envio_por_id(v_id_envio));

  dbms_output.put_line('------');
  dbms_output.put_line('Resultado: ' || v_pruebas_correctas || ' de ' || v_pruebas_total || ' pruebas correctas');
  rollback;
  dbms_output.put_line('Rollback hecho: no queda nada de la prueba.');
end;
/
