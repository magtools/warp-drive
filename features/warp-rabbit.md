# Warp RabbitMQ: estado, decisión y plan de modernización

## Objetivo

Restituir y modernizar el soporte opcional de RabbitMQ en Warp para un perfil
Magento/Adobe Commerce 2.4.8-p5: declararlo durante `warp init`, preservarlo al
regenerar los compose y levantarlo con `warp start`. El perfil moderno no
conserva compatibilidad con plugins o imágenes RabbitMQ legacy.

Para añadir RabbitMQ a un proyecto ya creado, el contrato implementado es
`warp rabbit add`. `warp rabbit enable` será un alias documentado del mismo
subcomando para expresar la intención de habilitar el servicio. Ambos realizan
un alta persistente: el servicio pasa a integrar los compose del proyecto y
arranca en los posteriores `warp start`; no equivale a un `up` puntual ni al
flujo aislado de `warp stress`. Si RabbitMQ ya aparece en `.env` o en el
compose activo, el comando no modifica nada. Si ya existe su volumen, aborta:
no realiza migraciones ni reinicializa datos.

El alcance es el framework CLI y sus plantillas. La configuración de
`app/etc/env.php` pertenece al proyecto Magento consumidor y no debe ser
escrita automáticamente por Warp.

## Hallazgos previos a esta implementación

1. El soporte existe sólo como receta opt-in: `.warp/setup/rabbit/rabbit.sh` y
   `.warp/setup/rabbit/tpl/rabbit.yml`.
2. El compose generado contiene `summasolutions/rabbitmq:${RABBIT_VERSION}` y
   versiones permitidas `3.7-management`, `3.8.23` y `3.9.13`; Gandalf sólo
   acepta `3.7-management`.
3. La receta añade el fragmento al *sample* de compose y escribe variables en
   `.env.sample`; no reconcilia de forma segura el compose y `.env` activos de
   un proyecto ya inicializado. Por ello, un `warp start` normal no puede crear
   RabbitMQ si el servicio no fue previamente generado.
4. El fragmento publica `15672` y declara `5672` como puerto expuesto del
   contenedor. No fija el bind del panel en loopback, no incorpora healthcheck
   y no define `RABBITMQ_DEFAULT_VHOST`.
5. `warp rabbit info` tiene un pequeño desajuste de ruta: informa
   `volumes/rabbit`, mientras que la receta monta `volumes/rabbitmq`.
6. `warp rabbit ssh` invoca directamente `docker-compose`, no el mecanismo de
   compatibilidad de Compose de Warp. Debe ser parte de la modernización del
   comando, pero no bloquea el cambio inicial de la plantilla.

## Por qué aparece `summasolutions/rabbitmq`

La evidencia del historial no aporta una razón funcional documentada. La
receta nació con la imagen oficial `rabbitmq:${RABBIT_VERSION}` en el commit
`73923cb` (2019-02-08) y pasó a `summasolutions/rabbitmq` en `d224098`
(2019-05-24), cuyo único mensaje es “Supporting summasolutions/rabbitmq at
wizard”. El diff sólo cambia el repositorio de imagen, el enlace de Docker Hub
y el default de versión: no explica un requisito de Magento ni una diferencia
de runtime.

Hay una **hipótesis verificable**, pero no confirmada por esa receta: el árbol
incluye `images/rabbitmq/3.7.14/Dockerfile`, que parte de `rabbitmq:3.7-management`
y activa `rabbitmq_delayed_message_exchange`. Eso puede haber motivado una
imagen corporativa en el pasado. Sin embargo, la plantilla no referencia ese
Dockerfile ni habilita el plugin.

El plugin no forma parte de la imagen oficial: es comunitario, su archivo `.ez`
se debe copiar al directorio de plugins y luego habilitarse con
`rabbitmq-plugins enable rabbitmq_delayed_message_exchange`. Esta operación es
posible como un `command` de Compose, igual que el patrón usado para instalar
`analysis-phonetic` en Elasticsearch, pero no es adecuada para RabbitMQ 4.3:
el proyecto fue archivado, depende de Mnesia y RabbitMQ eliminó Mnesia durante
el ciclo 4.3. Por lo tanto, **no hay que intentar instalarlo en
`rabbitmq:4.3.8-management`**.

Descargarlo o instalarlo en cada arranque tampoco sería una receta aceptable:
hace el inicio dependiente de la red, deja sin controlar la integridad del
binario y repite una mutación de runtime. Para el perfil objetivo no se incluye
el plugin ni una imagen derivada. Si en el futuro hiciera falta mensajería con
demora para una extensión, se evaluará de manera aislada quorum queues de
RabbitMQ 4.4 o TTL + dead-lettering; no son sustituciones transparentes de
`x-delayed-message`.

Conclusión: no hay una razón válida demostrada para seguir usando la imagen
privada como default. La imagen oficial reduce la dependencia de un registro
histórico y ofrece manifiestos para amd64 y arm64 para el tag propuesto.

## Referencias externas y criterio de compatibilidad

- Adobe documenta RabbitMQ 4.3 para Adobe Commerce 2.4.8-p5 y pide no usar
  `guest`/`guest` para AMQP.
- RabbitMQ restringe por defecto `guest` a loopback y recomienda cuentas nuevas
  con credenciales generadas fuera de un entorno efímero/local.
- Docker Hub publica la imagen oficial `rabbitmq:4.3.8-management`; el tag
  está deliberadamente fijado para evitar cambios de versión inesperados.

Fuentes: [requisitos de Adobe Commerce](https://experienceleague.adobe.com/en/docs/commerce-operations/installation-guide/system-requirements),
[configuración AMQP de Adobe Commerce](https://experienceleague.adobe.com/en/docs/commerce-operations/installation-guide/prerequisites/message-brokers/rabbitmq),
[control de acceso de RabbitMQ](https://www.rabbitmq.com/docs/access-control) y
[tag oficial 4.3.8-management](https://hub.docker.com/_/rabbitmq/tags?name=4.3.8-management).
Para el plugin: [repositorio y compatibilidad de delayed-message](https://github.com/rabbitmq/rabbitmq-delayed-message-exchange) y
[plugins comunitarios de RabbitMQ](https://www.rabbitmq.com/community-plugins).

La compatibilidad se debe validar por versión del proyecto consumidor: este
documento toma Magento/Adobe Commerce 2.4.8-p5 como perfil objetivo. Adobe
documenta RabbitMQ 4.3 para esa versión. Magento usa AMQP estándar mediante
`Magento_Amqp`; no requiere plugins RabbitMQ adicionales. Tras configurar AMQP,
`bin/magento setup:upgrade` crea las colas y exchanges requeridos. Una
extensión de terceros debe declarar y validar por separado cualquier plugin que
necesite.

## Diseño objetivo

El servicio opcional deberá tener esta forma conceptual en las plantillas de
compose:

```yaml
rabbitmq:
  image: rabbitmq:${RABBIT_VERSION}
  env_file: .env
  hostname: rabbitmq
  ports:
    - "127.0.0.1:${RABBIT_BINDED_PORT}:15672"
  environment:
    RABBITMQ_DEFAULT_USER: "${RABBITMQ_DEFAULT_USER}"
    RABBITMQ_DEFAULT_PASS: "${RABBITMQ_DEFAULT_PASS}"
    RABBITMQ_DEFAULT_VHOST: "${RABBITMQ_DEFAULT_VHOST}"
  volumes:
    - "./.warp/docker/volumes/rabbitmq:/var/lib/rabbitmq"
  networks:
    - back
  healthcheck:
    test: ["CMD", "rabbitmq-diagnostics", "-q", "ping"]
    interval: 10s
    timeout: 5s
    retries: 10
    start_period: 20s
```

No se publica `5672` al host. Los contenedores de la red `back` conectan por
`rabbitmq:5672`; la única publicación de host es el panel de gestión, ligada a
`127.0.0.1`. El puerto 5672 sigue disponible entre contenedores sin una entrada
`ports` ni `expose` explícita.

Defaults estructurales propuestos para el perfil nuevo:

```dotenv
RABBIT_VERSION=4.3.8-management
RABBIT_BINDED_PORT=8081
RABBITMQ_DEFAULT_USER=mage
RABBITMQ_DEFAULT_PASS=<secreto-unico-generado-por-proyecto>
RABBITMQ_DEFAULT_VHOST=/
```

`.env.sample` no debe contener un secreto reutilizable. Puede contener el
marcador o un valor seguro de ejemplo, pero `init` debe generar un secreto
distinto y escribirlo sólo en el `.env` del proyecto. Debe generarse con
`warp_env_random_password "$STRONG_PASSWORD_LENGTH"`, sin reutilizar ninguna
credencial de MariaDB. Si el usuario elige el servicio interactivamente, puede
ofrecer también ingreso manual del secreto.

El perfil monta un único `rabbitmq.conf` versionado para configurar
`management.path_prefix = /rabbitmq`. Esto permite publicar de forma segura la
UI/API por HTTPS a través del Nginx del proyecto. El broker sigue usando HTTP
sólo en la red Docker; TLS termina en Nginx. No se añade configuración de TLS,
clustering ni políticas al broker.

Sí se debe crear `.warp/docker/volumes/rabbitmq` antes de arrancar. La variante
Ubuntu de la imagen oficial utiliza UID/GID `999`; su entrypoint corrige la
propiedad de `/var/lib/rabbitmq` cuando Docker puede ejecutar el arranque como
root. `warp rabbit add` creará el directorio con permisos de proyecto y luego
validará el healthcheck. No debe hacer `sudo chown -R 999:999` sin pedir
confirmación: si Docker rootless, SELinux u otro montaje impiden la escritura,
el comando debe fallar con diagnóstico y ofrecer el `warp fix --rabbitmq`
explícito o una corrección manual autorizada.

## Plan de implementación

### Fase 0 — inventario y compatibilidad

1. Confirmar en una instalación limpia Magento 2.4.8-p5 que `Magento_Amqp` y
   `php-amqplib` están presentes; no añadir plugins RabbitMQ.
2. Registrar requisitos de extensiones de terceros como dependencias de esas
   extensiones, no como defaults de Warp.
3. Confirmar que la imagen PHP elegida por el proyecto tiene `php-amqplib`
   mediante Composer. La extensión PECL `amqp` no es requisito para
   `Magento_Amqp`/`php-amqplib`.

### Fase 1 — una fuente canónica para la receta

1. Reemplazar `.warp/setup/rabbit/tpl/rabbit.yml` por el servicio objetivo con
   imagen oficial, vhost y healthcheck.
2. Cambiar el wizard y Gandalf para aceptar el tag fijado `4.3.8-management`,
   generar usuario `mage` y una contraseña única mediante
   `warp_env_random_password`, independiente de MariaDB.
3. Evitar `echo >>` para variables repetibles. Añadir una función idempotente
   que establezca cada variable en un archivo indicado, preservando comentarios
   y valores no relacionados.
4. Mantener la opción RabbitMQ opt-in: no incorporar el servicio a todos los
   proyectos ni cambiar los `.env` existentes durante `warp update`.

### Fase 2 — generación y entornos activos

1. Definir un único compose canónico y generar desde él
   `docker-compose-warp.yml.dev` y `docker-compose-warp.yml.prod`; actualizar
   el compose activo según el perfil. La regeneración debe contener RabbitMQ en
   los tres artefactos cuando fue seleccionado.
2. Para un proyecto existente, `warp rabbit add` y el alias `warp rabbit
   enable` son idempotentes. Añaden variables al final de `.env` y el bloque
   YAML antes de `networks:` en compose activo/dev/prod; preparan los cambios
   antes de aplicarlos y restauran los originales si falla la escritura. No
   usan `warp update` ni reinician el wizard.
3. `rabbit add` crea `.warp/docker/volumes/rabbitmq`, no monta un config vacío
   ni inicia contenedores. Si aparece un problema de UID/GID al arrancar, se
   diagnostica y `fix --rabbitmq` pide confirmación antes de ejecutar el
   `sudo chown -R` limitado a ese volumen.

### Fase 3 — comando y observabilidad

1. Corregir `warp rabbit info`: ruta real, vhost, bind del panel y credenciales
   leídas desde el `.env` local del proyecto.
2. Adaptar `warp rabbit ssh` al resolver de Compose de Warp y a los binarios
   realmente disponibles en la imagen oficial; preferir un subcomando de
   diagnóstico (`rabbitmq-diagnostics`) frente a una promesa de shell que puede
   no existir en todas las variantes.
3. Añadir `warp rabbit health`, o documentar un smoke equivalente, que ejecute
   `rabbitmq-diagnostics -q ping` y reporte el estado de Compose.
4. Actualizar `rabbit_help.sh`, `init_help.sh`, README y la documentación
   funcional al modificar el contrato CLI.

### Fase 4 — integración Magento (fuera de Warp)

1. Tras comprobar que RabbitMQ está saludable, configurar `app/etc/env.php` del
   proyecto Magento de forma explícita:

   ```php
   'queue' => [
       'amqp' => [
           'host' => 'rabbitmq',
           'port' => '5672',
           'user' => 'mage',
           'password' => '<secreto-unico>',
           'virtualhost' => '/',
           'ssl' => false,
       ],
       'consumers_wait_for_messages' => 0,
   ],
   ```

2. No cambiar el consumidor global por defecto como parte del enablement del
   contenedor. Validar primero `bin/magento queue:consumers:list` y un
   consumidor del proyecto.
3. El secreto no debe llegar al repositorio: usar el mecanismo de secretos del
   proyecto o dejar `app/etc/env.php` fuera de Git cuando corresponda.

## Criterios de aceptación y pruebas

1. Un `warp init` nuevo que seleccione RabbitMQ genera `.env`, `.env.sample` y
   los compose activo/dev/prod de forma coherente, sin `guest` ni imagen
   `summasolutions`.
2. `warp rabbit add` y `warp rabbit enable` añaden RabbitMQ a un proyecto ya
   inicializado sin `reset` ni un segundo `init`; una segunda ejecución no
   duplica variables ni bloques YAML, y los siguientes `warp start` incluyen
   el servicio.
3. `warp start` inicia RabbitMQ y `docker-compose ... ps` lo muestra saludable.
4. Desde el contenedor PHP, `rabbitmq:5672` resuelve y acepta AMQP con las
   credenciales generadas; el host no puede conectarse a 5672 por un puerto
   publicado.
5. `http://127.0.0.1:${RABBIT_BINDED_PORT}` abre el panel con las credenciales
   generadas; no se publica en todas las interfaces.
6. Regenerar/activar perfiles dev y prod no elimina el servicio.
7. La prueba de Magento confirma `Magento_Amqp` y `php-amqplib`, configura AMQP
   sin instalar la extensión PECL y ejecuta un smoke de consumidor.
8. Mantener la validación mínima del repositorio: `./warp --help`, ayudas de
   init/start/stop/info y `./warp docker ps`; sumar `./warp rabbit --help` y un
   smoke de RabbitMQ cuando Docker esté disponible.

## Riesgos y decisiones pendientes

| Riesgo o decisión | Tratamiento |
| --- | --- |
| Una extensión requiere un plugin no estándar | No incluirlo como default. Revisar compatibilidad con RabbitMQ 4.3 y agregarlo sólo mediante un perfil explícito y reproducible. |
| El usuario ya tiene un volumen creado con otras credenciales | No sobrescribir `.env` ni reinicializar el volumen; documentar rotación/migración. |
| Puerto 8081 ocupado | El wizard valida el puerto y permite uno alternativo. |
| Bind mount no escribible por UID 999 | Crear el directorio antes del arranque, validar healthcheck y diagnosticar. No ejecutar `sudo chown` sin confirmación. |
| El panel debe ser accesible desde otra máquina | Mantener loopback por defecto; requerir opt-in explícito y advertencia de seguridad. |
| Password con caracteres problemáticos en `.env`/Compose | Generar y validar un alfabeto seguro para dotenv, o implementar escape probado. |
| Tag mutable pese a fijar versión | Como mejora posterior, permitir digest configurable tras validar el flujo de actualización. |

## Fuera de alcance inicial

- Compatibilidad con imágenes, RabbitMQ 3.x o plugins legacy.
- Instalar RabbitMQ o extensiones PHP en el host.
- Gestionar TLS, clustering, políticas HA o exposición remota del broker.
- Convertir el soporte de RabbitMQ en obligatorio para proyectos PHP genéricos.
