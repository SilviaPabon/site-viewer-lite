# Site Viewer Lite

API (Node + Fastify) y visor web (Vue + three.js) para ver edificios escaneados en 3D con datos seguros por cliente.

## Arrancar

Requiere Node 18 o superior.

```
npm start
```

`npm start` instala las dependencias y ejecuta `npm run dev`, que genera las nubes de puntos si faltan (`site-viewer-lite-starter/data/clouds/`), arranca la API en `:3000` y el visor en `http://localhost:5173`. Para abrirlo desde un iPad en la misma red: `http://<ip-del-computador>:5173`.

| Comando                | Qué hace                                                                  |
| ---------------------- | ------------------------------------------------------------------------- |
| `npm test`             | Pruebas automáticas de la API                                             |
| `npm run typecheck`    | Revisa los tipos de la API y del visor                                    |
| `npm run setup`        | Solo genera las nubes que falten (incluida la versión cortada `--truncate`) |
| `npm run format`       | Prettier sobre todo el repo                                               |

Para usar otro kit: `DATA_DIR=/ruta/al/kit/data npm run dev`.

## Parte A: API

Todas las rutas exigen `Authorization: Bearer <token>`. Los errores siempre llegan como `{ "error", "message" }`.

| Ruta                             | Respuesta                                                                                  |
| -------------------------------- | ------------------------------------------------------------------------------------------ |
| `GET /api/projects`              | Proyectos visibles: id, nombre, dirección, estado y cliente                                |
| `GET /api/projects/:id`          | Lo anterior más fechas, niveles y contactos. Lleva `ETag`, responde `304` y usa `Cache-Control: private` |
| `GET /api/projects/:id/spaces`   | Cuartos como cajas                                                                         |
| `GET /api/projects/:id/cloud`    | Binario PTS1 con soporte de `Range` (`206` / `416`) y `404` si el proyecto no tiene nube   |
| `POST /api/projects/:id/issues`  | `{ title, level, spaceId? }` → `201 { id }`                                                |

Cómo se cumplen las reglas del enunciado (cada una tiene pruebas en `api/src/modules/**/*.test.ts`):

1. **401**: un hook valida la sintaxis Bearer de RFC 6750 antes de cualquier ruta, incluidas las inexistentes.
2. **`internal` nunca sale**, gracias a tres capas independientes: el repositorio no lo carga, los DTO se arman por allowlist y el response schema descarta los campos no declarados (ADR-005).
3. **Contactos**: email y teléfono solo para el staff.
4. **Un proyecto ajeno es igual a uno inexistente**: mismo status, mismo cuerpo y mismos headers en el detalle, los espacios, la nube y los reportes.
5. **Nunca 500 por la entrada**: los params, el body y el content-type se validan con schema, sin conversión de tipos, y el JSON roto responde 400. Un error inesperado responde un 500 genérico sin detalles.
6. **ETag** calculado sobre la respuesta ya filtrada de cada usuario, con `304`, `private, no-cache` y `Vary: Authorization`.
7. **Range** servido con `@fastify/send`. Un proyecto sin nube responde 404.

Arquitectura: Screaming (un módulo por feature) con Clean ligera dentro de cada módulo. Las decisiones están en [`docs/adr.md`](docs/adr.md).

## Parte B: visor

- **Usuario → lista → ficha:** botones Staff / Acme / Brick. Las fechas vacías muestran "Not recorded"; email y teléfono aparecen solo si la API los envía (staff).
- **Escena 3D:** cuartos como cajas con eje Z hacia arriba, un color por nivel, OrbitControls (mouse y touch), tocar un cuarto abre su panel (área en m²/ft²) y filtro por nivel.
- **Nube de puntos:** se descarga y se parsea en un Web Worker con progreso real (bytes leídos / `Content-Length`). Las posiciones y los colores pasan al hilo principal como transferables, sin copiarse. Un archivo truncado se detecta comparando su tamaño con el N de la cabecera.
- **Cancelación:** botón Cancel; cambiar de proyecto o de usuario también cancela. Cada carga usa su propio worker y `terminate()` corta la descarga y el parseo. Un id de carga descarta cualquier mensaje viejo que ya estuviera en cola.
- **Errores:** todos se muestran con un mensaje y "Try again", nunca con `alert()`.
- **Rendimiento (iPad):**
  - **Un solo `THREE.Points`** con `BufferGeometry` para los 2 M de puntos: una sola llamada de dibujo.
  - **Colores en `Uint8` normalizados:** 6 MB en vez de 24 MB en float.
  - **Se dibuja solo cuando algo cambia** (cámara o datos), no 60 veces por segundo, y el pixel ratio se limita a 2.
  - **La descarga se escribe en un único buffer** reservado según `Content-Length`, sin juntar trozos en una copia aparte, y el progreso se envía como máximo unas 100 veces.
  - **Sin decimación:** con 2 M de puntos no se ve necesaria. Si en un iPad real va lento, el siguiente paso sería cargar un punto de cada k en el worker. No se ha medido en un dispositivo real.

## Arquitectura del sistema

```mermaid
flowchart TB
  subgraph WEB["Visor web · visor-web/"]
    direction TB
    VUE["Vue 3 + TypeScript<br/>(Vite)"]
    VM["Módulos: session · projects · viewer-3d<br/>point-cloud · issues · core"]
    THREE["three.js<br/>cuartos como cajas + OrbitControls"]
    WK["Web Worker<br/>descarga y parsea PTS1 con progreso"]
    VUE --- VM
    VM --> THREE
    VM --> WK
  end

  subgraph API["API · api/"]
    direction TB
    FY["Fastify + TypeBox<br/>(validación y response schema)"]
    MOD["Módulos: auth · projects · spaces<br/>point-cloud · issues · core"]
    LAY["Cada módulo: domain → application → infra"]
    FY --> MOD --> LAY
  end

  subgraph DATA["Datos (sin base de datos)"]
    JSON[("JSON del kit<br/>users · projects · spaces")]
    PTS[(".pts<br/>nubes de puntos")]
    MEM[("Issues en memoria")]
  end

  VM -->|"fetch + Bearer token"| FY
  WK -->|"GET /cloud (Range)"| FY
  LAY --> JSON
  LAY --> PTS
  LAY --> MEM

  subgraph TOOLS["Herramientas"]
    T1["TypeScript · npm workspaces · Vitest · Prettier"]
    T2["esbuild (paquete Lambda) · Terraform · GitHub Actions"]
  end
```

| Capa | Tecnologías | Para qué |
|---|---|---|
| Visor | Vue 3, TypeScript, Vite | Interfaz: selector de usuario, lista, ficha y reportes |
| 3D | three.js, Web Worker | Escena con cuartos y nube de 2 M de puntos sin bloquear la pestaña |
| API | Node 22, Fastify, TypeBox | Rutas, validación de toda entrada y respuestas filtradas por rol |
| Datos | JSON del kit, archivos `.pts`, memoria | El enunciado pide no usar base de datos |
| Pruebas | Vitest | Cada regla del enunciado tiene su prueba |
| Nube (extra) | CloudFront, S3, API Gateway, Lambda, SSM, ACM | Despliegue en AWS (sección siguiente) |
| Automatización | Terraform, GitHub Actions (OIDC), esbuild | Infraestructura como código y despliegue desde `dev` |

## Despliegue en AWS (extra, fuera del enunciado)

En local se cumple el enunciado exacto; en AWS cambia solo cómo se entrega la nube (ADR-014).

```mermaid
flowchart LR
  U["Navegador"] -->|HTTPS| CF["CloudFront<br/>site-viewer-lite.squirrelops.cloud"]

  CF -->|"/*"| SV[("S3 privado<br/>visor")]
  CF -->|"/api/*"| AG["API Gateway HTTP<br/>throttling 10 rps"]
  CF -->|"/clouds/* solo con firma válida"| SC[("S3 privado<br/>nubes .pts")]

  AG --> L["Lambda<br/>Fastify, mismas reglas que en local"]
  L -.->|"clave privada, al arrancar"| SSM[("SSM<br/>SecureString")]
  L -.->|"302 a /clouds/...?firma (30 s, un archivo)"| U

  GH["GitHub Actions<br/>push a dev"] -.->|"OIDC: tests, build, deploy"| L
  GH -.-> SV
```

1. **La API decide, CloudFront comprueba.** `GET /api/projects/:id/cloud` aplica las mismas reglas (401, 404 igual para ajeno e inexistente). Si hay permiso, responde `302` con `no-store` hacia un enlace firmado del mismo dominio, válido 30 s y para un solo archivo. Sin firma, o con la firma alterada o caducada, CloudFront responde `403`.
2. **Mismo código, dos adaptadores.** `server.ts` usa el disco (`200`/`206`); `lambda.ts` usa el firmado. Las pruebas cubren los dos.
3. **Nada público.** Los buckets solo se leen desde CloudFront (OAC). La clave privada vive solo en SSM; la pública está en `infra/keys/`.
4. **Sin contraseñas en CI.** GitHub entra por OIDC con un rol que solo acepta este repositorio y la rama `dev`, y solo puede subir código.
5. **Costo cero.** Free plan, presupuesto en 0 USD, sin Route 53 (el DNS está en Hostinger) y certificado ACM gratuito.

La infraestructura está en `infra/` (Terraform, aplicado a mano). Un push a `dev` ejecuta `.github/workflows/deploy-dev.yml`.

## Pendiente / con un día más

- Los reportes de problemas se guardan en memoria y se pierden al reiniciar. Habría que persistirlos en un archivo o una base de datos.
- Comparación de tokens en tiempo constante, o tokens hasheados.
- **Login real:** el enunciado pide un selector de token (staff, acme, brick) para cambiar de usuario y comprobar el aislamiento. En producción cada persona iniciaría sesión y recibiría solo su propio token. El aislamiento ya está en la API, así que el visor no cambiaría.
- **Pruebas del visor:** el enunciado solo exige las de la API, así que el visor no tiene pruebas automáticas. Las primeras serían el parser PTS1 (truncado y marca inválida) y la carrera de `useApi`/`useCloud` al cambiar de proyecto.
- **Tipos compartidos API ↔ visor:** hoy el visor importa los tipos con `import type` desde la carpeta de la API (ADR-013), así que quedan acoplados a la estructura del monorepo. Si se separan los repositorios: generar `openapi.json` con `@fastify/swagger` (a partir de los mismos schemas TypeBox) y los tipos del visor con `openapi-typescript`.

## Uso de IA

Claude Code (Anthropic) para planear, escribir código y pruebas, y redactar ADR. Cada decisión se revisó y discutió antes de aceptarla. Los commits realizados por @SilviaPabon.
