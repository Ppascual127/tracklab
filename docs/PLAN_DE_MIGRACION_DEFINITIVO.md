# Plan definitivo de migración de Kart Racing Pro Mods a TrackLab.com

**Objetivo:** publicar la aplicación en \`https://tracklab.com\`, con el código en GitHub, datos/autenticación/archivos en Supabase y despliegue automático, sin dependencia operativa de Base44.

**Regla de seguridad:** no apagar ni borrar Base44 hasta que la nueva web supere todas las pruebas de aceptación. Mantener la versión actual como respaldo durante el cambio.

## 0. Estado real comprobado (26-12-2026)

| Área | Estado verificado |
|---|---|
| Supabase | Proyecto \`track-lab\`, referencia \`rvewnsrjthrkvccnemny\`, activo/saludable, región \`eu-west-3\`, plan Free. |
| Esquema Supabase | Migraciones registradas \`20261212093100\` y \`20261226122148\`. Tablas \`profiles\`, \`categories\`, \`posts\`; RLS activado en las tres. |
| Datos Supabase | 7 categorías; 0 usuarios Auth; 0 perfiles; 0 posts. |
| Storage | Existe \`post-images\` público, límite 5 MB, MIME JPEG/PNG/WebP/GIF. No existe aún bucket privado de ZIP. |
| Edge Functions | No hay funciones desplegadas. |
| Seguridad | El asesor detecta funciones SECURITY DEFINER ejecutables por anon/authenticated (\`is_admin\`, \`increment_download\`), políticas permisivas duplicadas y una optimización de RLS pendiente. Hay que revisar/corregir antes de producción. |
| GitHub | Repo público \`Ppascual127/tracklab\`, rama \`main\`, permisos de escritura disponibles. Contiene preparación y documentación; todavía no contiene la aplicación migrada completa. |
| Base44 | Rama de preparación \`tracklab-supabase-migration-prep\`. Aplicación TanStack Start + React 19. Build y lint pasan en esa rama. |
| Dominio | No se ha verificado aquí la compra ni el acceso DNS de \`tracklab.com\`. |

**No ejecutar** \`supabase/migrations/202612260001_init.sql\` a ciegas: el proyecto real ya tiene migraciones y tablas. Primero hay que comparar el esquema existente con la migración preparada y crear cambios incrementales compatibles. La migración de preparación y el proyecto Supabase real no tienen todavía el mismo contrato: por ejemplo, el proyecto usa \`posts\` y \`file_url\`, mientras que el borrador de descarga usa RPC/campos de archivo distintos.

## 1. Congelar, respaldar y fijar el contrato

- [ ] Mantener la web Base44 actual publicada y funcional.
- [ ] Crear una rama de trabajo limpia en GitHub (por ejemplo \`migration/supabase-static\`); no desarrollar directamente sobre \`main\`.
- [ ] Exportar/respaldar entidades Base44: usuarios, categorías, posts, metadatos de imágenes y archivos. Guardar exportación fuera del repositorio público.
- [ ] Guardar copia de la configuración actual de Auth, Storage, políticas y migraciones de Supabase.
- [ ] Cerrar el modelo de datos único: \`profiles\`, \`categories\`, \`posts\`; definir nombres exactos para la ruta del ZIP privado, imágenes públicas, estados, slugs y relaciones.
- [ ] Decidir qué pasa con los usuarios existentes: Supabase no permite trasladar contraseñas de Base44 como si fueran texto; planificar registro/invitación y recuperación de contraseña.
- [ ] Definir URL temporal de pruebas y dominio final. Confirmar que se controla el DNS de \`tracklab.com\`.

**Salida de esta fase:** inventario y copia de seguridad recuperable; contrato de datos único aprobado.

## 2. Dejar Supabase listo y seguro

- [ ] Comparar el esquema real con \`supabase/migrations/\`; no recrear tablas ni borrar las 7 categorías existentes.
- [ ] Normalizar columnas y relaciones. Alinear \`posts.file_url\` con un campo que almacene solo la ruta del objeto ZIP privado (no una URL pública permanente).
- [ ] Revisar todas las políticas RLS con el principio de mínimo privilegio: lectura pública solo de categorías y mods publicados; escritura/gestión solo admin; cada usuario ve su perfil; ningún usuario puede cambiar su propio rol.
- [ ] Revisar \`is_admin()\`: evitar ejecución anónima, limitar permisos al rol autenticado y mantener un control de rol que no dependa de \`user_metadata\` editable por el usuario.
- [ ] Revisar \`increment_download()\`: evitar que anon pueda manipular contadores; decidir que el incremento solo se produzca dentro del flujo seguro de descarga.
- [ ] Resolver avisos de Supabase Advisors: SECURITY DEFINER expuestas, políticas SELECT permisivas duplicadas, llamada repetida a \`auth.uid()\` en RLS e índice de FK de autor.
- [ ] Crear y verificar RPC segura para cambiar roles, protegiendo contra degradar al último administrador.
- [ ] Verificar que todas las tablas expuestas tienen RLS y grants adecuados; RLS y permisos SQL son capas distintas.
- [ ] Probar con tres contextos separados: visitante anónimo, usuario normal y administrador.

**Salida de esta fase:** cero accesos anónimos a funciones privilegiadas, RLS probado y avisos críticos resueltos.

## 3. Storage y descargas privadas

- [ ] Mantener \`post-images\` público solo para imágenes que deban verse sin iniciar sesión; limitar subida, reemplazo y borrado a administradores.
- [ ] Crear bucket \`mod-archives\` privado para ZIP. No crear política de lectura pública ni SELECT directo para usuarios.
- [ ] Definir rutas de archivos estables por mod y nombre seguro; validar extensión, MIME y tamaño.
- [ ] Implementar subida, sustitución y borrado de ZIP solo para administradores.
- [ ] Implementar Edge Function \`download-mod\`: validar JWT, comprobar que el mod está aprobado y tiene archivo, incrementar el contador una sola vez, generar URL firmada de vida corta y devolverla.
- [ ] Alinear la función con el esquema real: no desplegar el borrador actual sin resolver la diferencia entre \`register_mod_download\`/\`archive_path\` y el proyecto actual \`increment_download\`/\`file_url\`.
- [ ] Usar la clave service-role exclusivamente dentro de la función; nunca en JavaScript del navegador, variables \`VITE_*\`, commits ni logs.
- [ ] Restringir CORS al dominio de producción y al entorno de pruebas; no dejar \`*\` en producción salvo justificación expresa.
- [ ] Probar descargas sin sesión, con usuario normal, con mod no aprobado, sin archivo, URL caducada y descarga válida; comprobar que el contador solo aumenta en la válida.

**Salida de esta fase:** imágenes públicas controladas y ZIP privados con descarga firmada y contador fiable.

## 4. Sustituir Base44 en el frontend

La aplicación actual no es una web estática: TanStack Start ejecuta funciones de servidor y depende de Base44. GitHub Pages no ejecuta ese backend.

- [ ] Convertir la aplicación a Vite + React SPA estática; retirar Cloudflare Worker/TanStack Start server runtime si ya no es necesario.
- [ ] Sustituir \`@base44/sdk\` por \`@supabase/supabase-js\` (versión fijada y lockfile actualizado).
- [ ] Crear un cliente Supabase único usando solo \`VITE_SUPABASE_URL\` y la publishable key.
- [ ] Reescribir AuthContext: sesión, estado de carga, login, registro, logout, OTP/verificación y recuperación/restablecimiento de contraseña.
- [ ] Configurar redirect URLs y plantillas de correo de Supabase Auth para preview y dominio final.
- [ ] Reemplazar \`createServerFn\` y \`context.getBase44()\` por consultas Supabase desde cliente protegidas por RLS o por Edge Functions para operaciones privilegiadas.
- [ ] Migrar lecturas de inicio, categorías, búsqueda, paginación y detalle de mods.
- [ ] Migrar administración: crear/editar/eliminar mods, categorías, usuarios y roles; validar siempre en base de datos, no solo ocultando botones.
- [ ] Migrar formularios de publicación y edición, validación de campos, imágenes principales, galerías y ZIP.
- [ ] Migrar descargas a la Edge Function privada.
- [ ] Revisar y retirar/reescribir MFA, consentimiento \`base44.mcp\`, AI Gateway y cualquier otro servicio Base44 detectado en el inventario.
- [ ] Si se conserva Discord, mover webhook a Edge Function/servidor con secreto; nunca al navegador.
- [ ] Sustituir cualquier URL \`*.base44.app\` o \`media.base44.com\` que siga siendo necesaria; copiar los archivos reales a Supabase Storage y verificar las referencias.
- [ ] Eliminar paquetes y plugins Base44 del \`package.json\`, \`vite.config.js\`, configuración, scripts y variables.
- [ ] Eliminar funciones de servidor y archivos obsoletos solo después de comprobar que ninguna pantalla los importa.
- [ ] Conservar el diseño y comportamiento de las páginas existentes: inicio, categoría, detalle de mod, login, registro, recuperación, panel admin, publicar, editar y mis publicaciones.

**Salida de esta fase:** búsqueda global sin dependencias ni llamadas Base44 en el runtime; app compilada como archivos estáticos.

## 5. Preparar GitHub Pages

- [ ] Subir a GitHub el código completo migrado, no solo los SQL y documentos.
- [ ] Configurar build de Vite para el despliegue final en raíz \`/\` con dominio propio. Para previsualizar en \`Ppascual127.github.io/tracklab/\`, usar una configuración de base path específica del entorno; no mezclar ambas rutas.
- [ ] Configurar TanStack Router (si se conserva) para el mismo base path.
- [ ] Añadir fallback SPA \`404.html\` para que las rutas profundas funcionen al abrir/recargar directamente una URL.
- [ ] Crear \`.github/workflows/deploy.yml\`: checkout, Node LTS, instalación reproducible, lint, tests, build, upload-pages-artifact y deploy-pages.
- [ ] Configurar permisos mínimos de Actions: contents read, pages write e id-token write; limitar despliegue a \`main\`.
- [ ] Añadir variables de build \`VITE_SUPABASE_URL\` y \`VITE_SUPABASE_PUBLISHABLE_KEY\` en GitHub Actions. Son datos públicos del cliente, pero no incluir service-role ni secretos.
- [ ] En GitHub > Settings > Pages, elegir GitHub Actions como fuente.
- [ ] Verificar que el repositorio es público: GitHub Pages con GitHub Free requiere repositorio público.
- [ ] Comprobar que el despliegue automático funciona con cada push a \`main\`.

**Salida de esta fase:** web estática disponible en URL de Pages y actualizada automáticamente al hacer push.

## 6. Configurar TrackLab.com

- [ ] Confirmar registrador, titularidad y acceso DNS del dominio \`tracklab.com\`. Si no está comprado, comprarlo: el dominio no es gratuito y se renueva normalmente cada año.
- [ ] En GitHub Pages, añadir \`tracklab.com\` como custom domain.
- [ ] En DNS, crear los registros A/AAAA de apex que indique la documentación vigente de GitHub y un CNAME de \`www\` hacia \`Ppascual127.github.io\`. No inventar IPs: copiar las oficiales de GitHub al hacer el cambio.
- [ ] Esperar propagación DNS y validar que GitHub detecta el dominio.
- [ ] Activar HTTPS y “Enforce HTTPS” cuando esté disponible.
- [ ] Elegir dominio canónico (recomendado: \`https://tracklab.com\`) y comprobar redirección de \`www\`.
- [ ] Actualizar Supabase Auth Site URL y Redirect URLs con \`https://tracklab.com\`, \`https://www.tracklab.com\` si se usa y las URLs de prueba.
- [ ] Actualizar CORS de Edge Functions al dominio final.
- [ ] Revisar metadatos SEO, sitemap, robots, favicon, enlaces, correo de soporte y URLs compartidas.

**Salida de esta fase:** dominio propio servido por GitHub Pages con HTTPS y Auth funcionando en ese dominio.

## 7. Migrar datos y usuarios

- [ ] Importar categorías conservando sus slugs y orden, evitando duplicar las 7 que ya existen.
- [ ] Exportar e importar posts desde Base44; mapear IDs antiguos de categoría a UUID nuevos de Supabase.
- [ ] Migrar imágenes descargando los ficheros originales y subiéndolos a \`post-images\`; actualizar rutas y textos alternativos.
- [ ] Migrar ZIP originales a \`mod-archives\` privado; nunca copiar una URL temporal Base44 como ruta definitiva.
- [ ] Migrar campos de título, versión, descripción, requisitos, pasos, autor, estado, galería, nombre/tamaño del ZIP y contador.
- [ ] Resolver usuarios: invitar/recrear cuentas y pedir que establezcan contraseña mediante Auth; no intentar copiar hashes/contraseñas de Base44.
- [ ] Crear el administrador propietario de forma controlada. Mantener el registro público desactivado o limitado hasta confirmar el primer admin; después decidir si se abre el registro.
- [ ] Comprobar recuentos, slugs, relaciones, imágenes y archivos tras la importación.
- [ ] Mantener Base44 como fuente de respaldo hasta firmar el resultado de la migración.

**Salida de esta fase:** datos comprobados y cuentas listas para entrar en la nueva web.

## 8. Pruebas obligatorias antes de cambiar el dominio

- [ ] Visitante: abre inicio, ve categorías y mods publicados; no ve borradores ni panel admin.
- [ ] Usuario: se registra/inicia sesión, cierra sesión, recupera contraseña y mantiene sesión al recargar.
- [ ] Usuario: no puede crear, editar, borrar mods ni cambiar roles manipulando peticiones.
- [ ] Administrador: puede crear/editar/borrar categorías y mods, subir imágenes y subir/reemplazar ZIP.
- [ ] Descarga: solo usuarios autenticados descargan mods aprobados; cada descarga válida suma exactamente uno.
- [ ] Seguridad: ZIP no accesible por URL pública ni por Storage SELECT; service-role no aparece en el bundle.
- [ ] Rutas: inicio, categorías y detalle funcionan al navegar, recargar y abrir enlaces directos.
- [ ] Responsive: móvil, tablet y escritorio; imágenes y formularios.
- [ ] Rendimiento: carga inicial, imágenes, paginación y descargas dentro de cuotas razonables.
- [ ] Calidad: lint, build y pruebas automatizadas pasan; GitHub Actions queda verde.
- [ ] Revisar Supabase Advisors después de las correcciones y volver a probar RLS con anon/user/admin.

**Criterio de aceptación:** ninguna función crítica depende de Base44 y todas las pruebas anteriores pasan en el dominio final.

## 9. Cambio definitivo y retirada de Base44

- [ ] Congelar temporalmente cambios en Base44 durante la última sincronización.
- [ ] Hacer exportación final y reconciliar los cambios de última hora.
- [ ] Desplegar la versión candidata en GitHub Pages.
- [ ] Validar Auth, Storage, descargas y panel admin en \`tracklab.com\`.
- [ ] Cambiar el enlace público/comunicaciones al dominio nuevo.
- [ ] Mantener Base44 disponible como rollback durante un periodo de observación.
- [ ] Tras confirmar estabilidad, retirar secretos, webhooks y conexiones que ya no se utilicen en Base44.
- [ ] Confirmar con una búsqueda final que no queda SDK, endpoint, dominio, server function ni almacenamiento Base44 en producción.
- [ ] Solo entonces cancelar/abandonar Base44 y declarar TrackLab independiente.

## 10. Coste y límites del objetivo 0 €

- GitHub Pages puede alojar gratis un sitio estático en un repositorio público y admite dominio propio.
- Supabase Free cuesta 0 USD/mes, pero el proyecto puede pausarse tras una semana de inactividad. Incluye límites de base de datos, almacenamiento y transferencia; las descargas de ZIP consumen transferencia y pueden hacer insuficiente el plan.
- El dominio \`.com\` tiene coste de compra y renovación anual; no es parte gratuita de GitHub Pages.
- No prometer coste total cero: objetivo realista = **0 €/mes de hosting dentro de límites + renovación anual del dominio**. Si crecen las descargas o se necesita disponibilidad sin pausas, habrá que presupuestar un plan de pago o almacenamiento/CDN alternativo.

## Enlaces oficiales

- GitHub Pages: https://docs.github.com/en/pages
- Despliegue automático con Actions: https://docs.github.com/en/get-started/start-your-journey/deploying-your-website-automatically
- Dominio personalizado: https://docs.github.com/en/pages/configuring-a-custom-domain-for-your-github-pages-site
- HTTPS en Pages: https://docs.github.com/en/pages/getting-started-with-github-pages/securing-your-github-pages-site-with-https
- Supabase pricing: https://supabase.com/pricing
- Seguridad y RLS: https://supabase.com/docs/guides/database/secure-data
- Supabase Auth redirect URLs: https://supabase.com/docs/guides/auth/redirect-urls
- Supabase Storage: https://supabase.com/docs/guides/storage
- Supabase Edge Functions: https://supabase.com/docs/guides/functions
