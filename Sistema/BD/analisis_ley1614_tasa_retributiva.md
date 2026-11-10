# Ley 1614/2000 y normas complementarias: análisis para la base de datos

Objetivo: definir con datos reales la tasa retributiva del ERSSAN y revisar qué otras reglas de la Ley afectan lo ya construido. No es asesoramiento legal.

## 1. Fuentes y límites de la lectura

| Fuente | Cómo se leyó | Confianza |
|---|---|---|
| Ley 1614/2000 (archivo del proyecto, 38 páginas) | PDF escaneado sin texto: OCR completo y verificación visual de los arts. 22 y 54 | Alta |
| Reglamentos tarifarios para permisionarios y concesionarios (archivos del proyecto) | Texto completo, búsqueda de menciones | Alta |
| Decreto reglamentario 18.880/2002, art. 30 y art. 162 | Texto web (Justia); el art. 162 solo por extracto de buscador | Alta (art. 30), media (art. 162) |
| Resolución ERSSAN N.º 3 del 23-12-2009 (tasa del año 2010) | Solo extractos de buscador; no abrí el texto completo | Media |
| Informe de la Contraloría (ejercicio 2007) y Acta ERSSAN 672/2018 | Extractos de buscador | Media |
| Balance Anual de Gestión Pública del ERSSAN, ejercicio 2015 (sitio del Ministerio de Economía) | Texto completo | Alta, pero es de 2015 |
| Formulario de declaración jurada de la tasa | Copia no oficial en un sitio de documentos | Baja |

No encontré ninguna resolución del ERSSAN posterior a 2010 que fije un porcentaje distinto. Eso no prueba que no exista: hay que confirmarlo con el ERSSAN (sección 8).

## 2. La tasa retributiva: qué dice la norma

| Regla | Fuente |
|---|---|
| La crea la Ley; la fija el ERSSAN cada año; la pagan los usuarios y la perciben los prestadores | Ley, art. 22 |
| Tope: 2 % de cada facturación por el importe retributivo del servicio, sin impuestos, tasas ni contribuciones | Ley, art. 22 |
| Debe ir en la factura individual y discriminada | Ley, art. 22 |
| Se suma a la factura como una línea o ítem claramente identificable | Decreto 18.880, art. 30 |
| Aplica a toda facturación con tarifas reguladas, cualquiera sea el tamaño, la condición o el título jurídico de la prestación | Decreto 18.880, art. 30 |
| El ERSSAN puede fijar porcentajes distintos según categorías de prestadores | Decreto 18.880, art. 30 |
| La fija una vez por año calendario y la difunde en la Gaceta Oficial | Decreto 18.880, art. 30 |
| Los permisionarios la perciben e integran | Decreto 18.880, art. 162 |
| Ambos reglamentos tarifarios remiten a ese art. 30 | Reglamento permisionarios art. 42; concesionarios art. 56 |
| No facturarla es una violación grave del prestador | Decreto 18.880, art. 30 |
| Sus excedentes bajan la tasa del año siguiente | Ley, art. 23 |

## 3. Porcentajes aplicables

| Régimen | Tipo de prestadora | Porcentaje | Respaldo |
|---|---|---|---|
| Permisionario y concesionario | Los 5 tipos (comisión vecinal, junta de saneamiento, aguatería privada, ESSAP, otros) | **2,00 %** | Res. ERSSAN N.º 3/2009 (todos los prestadores, año 2010); informe de la Contraloría; tope legal |

### El umbral de 200 conexiones

Pytyvora informa que la tasa se aplica a partir de 200 usuarios. Lo que encontré:

| Qué | Fuente | Lectura |
|---|---|---|
| El ERSSAN habla de "prestadores con mayor a 200 conexiones" que están obligados a presentar una **declaración jurada mensual** de la tasa | Balance Anual de Gestión Pública 2015 del ERSSAN | Confirma que el umbral de 200 existe en la práctica del ERSSAN, pero para la declaración jurada |
| La tasa se aplica a toda facturación regulada "cualquiera sea el tamaño" del prestador | Decreto 18.880, art. 30 | En el texto, no hay exención por tamaño |
| El ERSSAN puede fijar porcentajes distintos por categorías de prestadores | Decreto 18.880, art. 30 | Sería el mecanismo legal para eximir a los pequeños; no encontré la resolución que lo haga |

Conclusión: **parcialmente confirmado**. El umbral de 200 conexiones es real, pero lo hallado lo vincula a la obligación de presentar la declaración jurada, no a la exención de facturar la tasa. Queda sin respuesta si los prestadores de 200 conexiones o menos deben facturarla. Requiere confirmación escrita del ERSSAN.

Para no depender de esa respuesta, la base guarda la tasa por tramos de conexiones: un tramo "más de N conexiones". Si el ERSSAN confirma el umbral de 200, se carga el tramo 200; si confirma que aplica a todos, se carga el tramo 0.

Conclusión sobre régimen y tipo: la norma no distingue por régimen ni por tipo de prestadora. Hasta donde llega la evidencia, rige un único porcentaje del 2 %, que además es el tope legal. La tabla por régimen y tipo se mantiene porque el art. 30 deja abierta la diferenciación, pero hoy tendría diez filas iguales.

**Pendiente de confirmar:** que el 2 % siga vigente en 2026 y si rige para prestadores de 200 conexiones o menos.

## 4. Qué entra y qué no en la base de cálculo

| Concepto del comprobante | ¿Lleva tasa? | Fuente |
|---|---|---|
| Cargo fijo | Sí | Decreto art. 30 |
| Cargo variable por consumo | Sí | Decreto art. 30 |
| Consumo presunto | Sí | Decreto art. 30 |
| Intereses y recargos por mora | Sí | Decreto art. 30 |
| Derecho de conexión | No | Decreto art. 30 |
| Desconexión y reconexión (corte y reposición) | No | Decreto art. 30 |
| Cargos por medidores y accesorios | No | Decreto art. 30 |
| Impuestos, tasas y contribuciones | No | Ley art. 22; Decreto art. 30 |

## 5. Ejemplo con Pytyvora (los 20.000 Gs son la tarifa sin tasa)

Pytyvora tiene hoy 100 usuarios. Con el tramo de 200 conexiones, **no se le aplica tasa**: el comprobante es de 20.000 Gs. El cuadro siguiente muestra qué pasaría si superara las 200 conexiones, o si el ERSSAN confirma que la tasa rige para todos.

| Concepto | Monto |
|---|---|
| Cuota fija aprobada | 20.000 Gs |
| Tasa retributiva (2 %) | 400 Gs |
| **Total del comprobante** | **20.400 Gs** |
| Tasa mensual con 100 usuarios que pagan | 40.000 Gs |
| Tasa mensual con 201 usuarios que pagan | 80.400 Gs |

Que los 20.000 Gs excluyen la tasa se apoya en que las resoluciones tarifarias del ERSSAN para permisionarios aclaran que las tarifas no incluyen impuestos y que queda a cargo del prestador agregar la tasa correspondiente (Acta 672/2018). Falta confirmar qué hace hoy Pytyvora.

## 6. Obligación de depósito mensual

El prestador deposita **antes del día 10 de cada mes**, en la cuenta del ERSSAN, el total de lo **percibido** por la tasa hasta el último día hábil del mes anterior, sin importar el vencimiento de cada factura ni la forma de pago (Decreto art. 30). Es un criterio de caja: cuentan los pagos parciales.

La mora en el depósito genera intereses desde el devengamiento, a la tasa que se regule para la mora de los usuarios, y es una infracción (Decreto art. 30).

Existe una declaración jurada mensual de la tasa (copia no oficial del formulario).

Consecuencias para la base:
- Hay que saber cuánto de cada pago corresponde a la tasa (prorrateo por pago parcial).
- El depósito mensual es un egreso de categoría `TASA_ERSSAN` con vencimiento el día 10.

## 7. Otros hallazgos que afectan lo ya construido

| Artículo | Qué exige | Estado en la base | Acción propuesta |
|---|---|---|---|
| Ley art. 54 | Intimación previa y fehaciente de pago por **quince días desde la recepción** | `DIAS_GRACIA_CORTE`: valor por defecto 10, mínimo 5 | Mínimo 15 y defecto 15 (aplicado en el 11H) |
| Ley art. 54 | Corte con deuda de **más de tres meses** de retraso | `DIAS_MORA_CORTE`: defecto 92, mínimo 30 | Mínimo 92 (aplicado en el 11H) |
| Ley art. 35 g) | Recibir la factura con **no menos de diez días** de anticipación al vencimiento | `DIAS_VENCIMIENTO`: defecto 10, rango 5 a 10 | Rango 10 a 30 (aplicado en el 11H) |
| Ley art. 54 | Reponer el servicio en **24 horas** tras el pago total **o su novación** | Regla de reactivación solo con saldo cero | La novación es el plan de pago (11J); medir las 24 horas |
| Ley art. 54 | El corte no libera del cargo fijo durante la interrupción | Se resuelve en el procedimiento de emisión | Seguir emitiendo cargo fijo a conexiones cortadas |
| Ley art. 54 | Notificar el corte al ERSSAN | No hay registro | Registrar la notificación (pendiente) |
| Ley art. 54 y Decreto art. 19 e) | La intimación va al **domicilio declarado**; la certificación de deuda exige nota o telegrama | El aviso es digital (tres canales) | Validar con el ERSSAN si el medio digital es "fehaciente"; prever nota impresa |
| Ley art. 37 b) y Decreto art. 30 | Desconexión: cargo único; reconexión y medidor son conceptos tarifarios | `TIPO_CARGO` solo tiene el cargo fijo, el variable y el de conexión | Agregar cargos ocasionales cuando haya tarifa |
| Reglamento permisionarios art. 61 | Corte y reposición: tarifa fijada en el estudio tarifario | Sin cargo en el catálogo | Es la consulta pendiente a Pytyvora sobre la reposición |
| Reglamento permisionarios art. 62 | Interés máximo: tasa activa del BCP; gastos de cobro hasta 2 % | Ya implementado | Sin cambios |
| Ley art. 35 j) | Reintegros con el mismo criterio que los cargos por mora | Saldo a favor sin interés | Revisar si un usuario pide devolución |
| Ley art. 48 | La medición tiende a generalizarse, con categorías de cuota fija | Plan Básico (cuota fija) y Estándar (medición) | Citar en la tesis |

## 8. Pendientes externos

1. ERSSAN: confirmar el porcentaje de la tasa vigente en 2026, si hay porcentajes diferenciados por categoría y si los prestadores de 200 conexiones o menos deben facturarla.
2. ERSSAN: confirmar si la intimación digital cumple "fehaciente".
3. ERSSAN: confirmar el formulario y el mecanismo actual de la declaración jurada.
4. Pytyvora: confirmado por la prestadora que los 20.000 Gs no incluyen la tasa y que hoy no la aplica por tener menos de 200 usuarios; falta el respaldo escrito del ERSSAN.
5. Pytyvora: si cobra algo por corte y reposición.

## 9. Para la tesis

- La sección 2.4.1.2 solo cita el tope del 2 %; agregar el art. 30 del Decreto 18.880 y la Resolución ERSSAN N.º 3/2009.
- La sección 2.7.3 fija 10 días de gracia: contradice el art. 54 (15 días desde la recepción).
- Mencionar el depósito mensual antes del día 10 y la declaración jurada como parte de los reportes.
- El corte "automático" necesita una redacción que contemple la intimación fehaciente y la notificación al ERSSAN.

## 10. Intereses, plan de pago y corte (texto completo del Reglamento de Calidad)

Fuente: Reglamento de Calidad en la Prestación del Servicio, arts. 78 y 81 para Permisionarios (arts. 106 y 109 para Concesionarios, con las mismas reglas). Los dos reglamentos ya estaban en el proyecto.

### Intereses

| Qué | Fuente | Alcance |
|---|---|---|
| Interés por mora: la tasa de interés activa promedio para operaciones a 30 días, vigente en el mercado financiero local, según la última publicación del BCP | Calidad, art. 78 inc. 2 | Todos |
| Tope de lo que puede aplicar la prestadora: la tasa de interés activa nominal promedio en moneda nacional informada por el BCP | Tarifario Permisionarios art. 62; Tarifario Concesionarios art. 95 | Todos |
| Bonificación opcional si se paga hasta 20 días después del vencimiento, con un "segundo vencimiento" en la factura | Calidad, art. 78 inc. 2 | Todos |
| Los intereses se capitalizan mensualmente hasta el pago | Calidad, art. 78 inc. 8 | Todos |
| En un convenio de pago, la prestadora **no puede aplicar una tasa de financiación distinta** a la de mora | Calidad, art. 78 inc. 5 | Todos |
| Gastos de gestión administrativa y extrajudicial: máximo 2 % de la deuda | Tarifario, mismos artículos | Todos |
| Cobranza extrajudicial: el deudor no paga más del 10 % del total adeudado, con intereses, en gastos y honorarios | Calidad, art. 78 inc. 8 | Todos |

Conclusión: ninguna norma fija un porcentaje; fijan la tasa activa del BCP, que varía. No depende del tipo de prestadora ni del régimen: permisionarios y concesionarios tienen las mismas reglas. El interés del plan de pago es el de mora.

### Imputación de los pagos (art. 78 inc. 5)

- Ningún pago se imputa a una cuenta distinta de la que figura en la factura.
- Si el usuario tiene deudas en mora anteriores incluidas en la factura o intimadas, el pago se imputa primero a esa deuda, con los intereses hasta el vencimiento. El saldo queda como pago a cuenta de la siguiente factura.
- **Orden de un pago parcial:** impuestos y tasas; financiamientos concedidos; recargos moratorios pendientes; servicios ocasionales; servicios regulares, en ese orden.
- Los convenios de pago fraccionan la deuda e incorporan la cuota en las facturas futuras. La falta de pago de una factura que incluya deuda financiada permite a la prestadora dar por decaído el acuerdo y reclamar el crédito por vía judicial.

### Medios de pago (art. 78 inc. 4)

Se prohíbe aplicar recargos, comisiones o intereses por aceptar medios electrónicos, débito automático o tarjetas. **La comisión de Pagopar no puede trasladarse al usuario.**

### Corte por falta de pago (art. 81)

1. **Mora mínima:** tres facturas total o parcialmente impagas, cualquiera sea el concepto. Si la prestadora concedió un plan de financiamiento por una mora anterior igual o mayor, la mora en **una** cuota hace vencida la deuda financiada y habilita la suspensión.
2. **Intimación:** al domicilio registrado, por **telegrama colacionado**, que es medio fehaciente aunque no se reciba. Debe indicar el monto de la deuda con recargos, el valor de la desconexión y la reconexión, y dar 15 días desde la notificación.
3. **Plazo en días hábiles:** el art. 3 inc. 27 define "plazo" como días corridos hábiles, los laborables de la Administración Pública Central. La Ley habla de quince días contados desde la recepción.
4. **Corte:** vencido el plazo sin pago, se corta y se genera un crédito a favor de la prestadora igual al cargo de desconexión.
5. **Reconexión:** previo pago íntegro de la deuda, el cargo fijo devengado durante la suspensión y los cargos de desconexión y reconexión. La prestadora tiene **24 horas desde el requerimiento**; el exceso da un crédito al usuario, descontado de la primera factura posterior.
6. **Eximente:** no se suspende si la mora se debe a una causa de la prestadora; el usuario debe avisar dentro de las 24 horas de recibir el preaviso, y esto no suspende los 15 días. La prestadora puede conceder una prórroga especial.
7. **Corte definitivo (art. 84):** si el corte dura más de seis meses seguidos, con retiro del medidor y del ramal.

### Información mensual al ERSSAN (art. 85, anexos XVI y XVII)

Antes del día 10 de cada mes: conexiones por condición (incluidas las cortadas), volúmenes facturados y micromedidos, gastos por rubro (remuneraciones, energía, químicos, conservación, depreciación, gastos generales), ingresos (ventas de agua, otros ingresos como multas e intereses), cuentas facturadas, cobradas y por cobrar, e inversión.

### Días hábiles y calendario de feriados

| Qué | Fuente | Efecto |
|---|---|---|
| "Plazo" son días corridos hábiles: los laborables para la Administración Pública Central | Reglamento de Calidad, art. 3 inc. 27 (permisionarios) e inc. 29 (concesionarios) | Los 15 días de la intimación se cuentan en días hábiles |
| El horario general de los funcionarios del Poder Ejecutivo es de **lunes a viernes**, de 07:00 a 15:00 (40 horas semanales) | Decreto 11.783/2001, art. 1, que reglamenta el art. 59 de la Ley 1626/2000 | **El sábado no es día hábil** para este cómputo, aunque la prestadora trabaje los sábados |
| 12 feriados nacionales, más hasta 3 adicionales que puede decretar el Poder Ejecutivo | Ley 7544/2025, según la prensa (no leí el texto de la ley) | Hay que cargar también los feriados decretados durante el año |
| Se pueden trasladar al lunes más cercano: 1 de marzo, 12 de junio, 20 de junio y 29 de septiembre | Ley 7544/2025, según la prensa | La fecha efectiva puede diferir de la fecha de la ley |

Las fuentes del calendario son prensa y calendarios comerciales, que discrepan en algunas fechas (por ejemplo, el traslado de la Batalla de Boquerón en 2026 y varias fechas de 2027). Por eso la tabla `FERIADO` marca como provisorias las fechas movibles y carga las dos candidatas: un feriado de más alarga el plazo, y uno de menos lo acorta. Antes de usarlo, verificar con el calendario del Ministerio de Trabajo y los decretos de la Presidencia.

El sistema no calcula un plazo si falta el calendario del año en que cae: se detiene con el error ORA-20062 y no se corta.
