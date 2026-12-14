// Respaldo semanal de la hoja "PERFUMES PYTHON" en la carpeta
// "Respaldos Perfuteca" de Google Drive. No depende de la app ni del backend.
//
// Instalación (una vez, desde la computadora):
//   1. Abrir la hoja → Extensiones → Apps Script. Nombre del proyecto: "Respaldo Perfuteca".
//   2. Pegar este archivo completo y guardar (Ctrl + S).
//   3. ⚙️ Configuración del proyecto → Zona horaria: (GMT-05:00) Lima.
//   4. Editor: elegir `activarRespaldoSemanal` → ▶ Ejecutar → aceptar permisos
//      ("Google no verificó esta app" → Configuración avanzada → Ir a ... → Permitir).
//   5. Comprobar: ⏰ Activadores muestra `respaldarPlanilla` (semanal, domingo 3-4 a. m.)
//      y en Drive existe "Respaldos Perfuteca" con la copia del día.
//
// Guarda las últimas CONSERVAR copias; las más viejas van a la papelera.
// No mover ni renombrar la carpeta. Instalado el 2026-12-13.

const CARPETA = 'Respaldos Perfuteca';
const CONSERVAR = 8; // copias que se guardan (8 semanas)

function respaldarPlanilla() {
  const hoja = SpreadsheetApp.getActiveSpreadsheet();
  const archivo = DriveApp.getFileById(hoja.getId());
  const carpeta = obtenerCarpeta_();
  const fecha = Utilities.formatDate(new Date(), 'America/Lima', 'yyyy-MM-dd');
  archivo.makeCopy(hoja.getName() + ' – respaldo ' + fecha, carpeta);
  borrarViejos_(carpeta);
}

function obtenerCarpeta_() {
  const it = DriveApp.getFoldersByName(CARPETA);
  return it.hasNext() ? it.next() : DriveApp.createFolder(CARPETA);
}

// Solo toca archivos de esa carpeta cuyo nombre diga "respaldo".
function borrarViejos_(carpeta) {
  const copias = [];
  const it = carpeta.getFiles();
  while (it.hasNext()) {
    const f = it.next();
    if (f.getName().indexOf('respaldo') !== -1) copias.push(f);
  }
  copias.sort((a, b) => b.getDateCreated() - a.getDateCreated());
  copias.slice(CONSERVAR).forEach(f => f.setTrashed(true));
}

// Ejecutar UNA sola vez: programa el respaldo de cada domingo y hace el primero.
function activarRespaldoSemanal() {
  ScriptApp.getProjectTriggers()
    .filter(t => t.getHandlerFunction() === 'respaldarPlanilla')
    .forEach(t => ScriptApp.deleteTrigger(t));
  ScriptApp.newTrigger('respaldarPlanilla')
    .timeBased()
    .onWeekDay(ScriptApp.WeekDay.SUNDAY)
    .atHour(3)
    .create();
  respaldarPlanilla();
}
