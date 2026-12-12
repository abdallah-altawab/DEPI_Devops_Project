const rows = document.querySelector("#appointment-rows");
const dialog = document.querySelector("#appointment-dialog");
const form = document.querySelector("#appointment-form");
const notice = document.querySelector("#notice");
const search = document.querySelector("#search-input");
let appointments = [];
let searchTerm = "";

const dateFormat = new Intl.DateTimeFormat(undefined, {
  weekday: "short", month: "short", day: "numeric", year: "numeric",
});
const timeFormat = new Intl.DateTimeFormat(undefined, {
  hour: "numeric", minute: "2-digit",
});

async function request(path, options = {}) {
  const response = await fetch(path, {
    ...options,
    headers: { "Content-Type": "application/json", ...options.headers },
  });
  if (!response.ok) {
    let message = `Request failed (${response.status})`;
    try {
      const body = await response.json();
      message = Array.isArray(body.detail)
        ? body.detail.map((item) => item.msg).join("; ")
        : body.detail || message;
    } catch { /* Keep the HTTP status message. */ }
    throw new Error(message);
  }
  return response.status === 204 ? null : response.json();
}

function announce(message, isError = false) {
  notice.textContent = message;
  notice.classList.toggle("is-error", isError);
  notice.hidden = false;
}

function localInputValue(value) {
  const date = new Date(value);
  date.setMinutes(date.getMinutes() - date.getTimezoneOffset());
  return date.toISOString().slice(0, 16);
}

function makeCell(className, value) {
  const cell = document.createElement("td");
  if (className) cell.className = className;
  cell.textContent = value;
  return cell;
}

function render() {
  const now = new Date();
  const upcoming = appointments
    .filter((item) => new Date(item.appointment_at) >= now)
    .sort((a, b) => new Date(a.appointment_at) - new Date(b.appointment_at));
  const todayKey = now.toDateString();
  const today = appointments.filter(
    (item) => new Date(item.appointment_at).toDateString() === todayKey,
  ).length;

  document.querySelector("#total-count").textContent = appointments.length;
  document.querySelector("#upcoming-count").textContent = upcoming.length;
  document.querySelector("#today-count").textContent = today;
  document.querySelector("#next-session").textContent = upcoming.length
    ? timeFormat.format(new Date(upcoming[0].appointment_at)) : "—";
  document.querySelector("#next-patient").textContent = upcoming.length
    ? upcoming[0].patient_name : "No upcoming appointments";

  const visible = appointments
    .filter((item) => `${item.patient_name} ${item.notes || ""} ${item.status}`
      .toLowerCase().includes(searchTerm))
    .sort((a, b) => new Date(a.appointment_at) - new Date(b.appointment_at));
  rows.replaceChildren();
  for (const item of visible) {
    const date = new Date(item.appointment_at);
    const row = document.createElement("tr");
    const dateCell = document.createElement("td");
    dateCell.className = "date-cell";
    const dateText = document.createElement("strong");
    dateText.textContent = dateFormat.format(date);
    const timeText = document.createElement("span");
    timeText.className = "date-time";
    timeText.textContent = timeFormat.format(date);
    dateCell.append(dateText, timeText);
    row.append(dateCell);
    const patientCell = document.createElement("td");
    patientCell.className = "patient-cell";
    const avatar = document.createElement("span");
    avatar.className = "patient-avatar";
    avatar.setAttribute("aria-hidden", "true");
    avatar.textContent = item.patient_name.trim().charAt(0).toUpperCase();
    const patientName = document.createElement("span");
    patientName.className = "patient-name";
    patientName.textContent = item.patient_name;
    patientCell.append(avatar, patientName);
    row.append(patientCell);
    row.append(makeCell("notes-cell", item.notes || "No notes"));

    const statusCell = document.createElement("td");
    const status = document.createElement("span");
    status.className = `status-badge status-${String(item.status).toLowerCase()}`;
    status.textContent = item.status;
    statusCell.append(status);
    row.append(statusCell);

    const actions = document.createElement("td");
    actions.className = "action-cell row-actions";
    const edit = document.createElement("button");
    edit.className = "action-button";
    edit.type = "button";
    edit.textContent = "Edit";
    edit.setAttribute("aria-label", `Edit ${item.patient_name}`);
    edit.addEventListener("click", () => openEditor(item));
    const remove = document.createElement("button");
    remove.className = "action-button delete";
    remove.type = "button";
    remove.textContent = "Delete";
    remove.setAttribute("aria-label", `Delete ${item.patient_name}`);
    remove.addEventListener("click", () => deleteAppointment(item));
    actions.append(edit, remove);
    row.append(actions);
    rows.append(row);
  }

  const isEmpty = visible.length === 0;
  document.querySelector("#table-wrap").hidden = isEmpty;
  document.querySelector("#empty-state").hidden = !isEmpty;
  document.querySelector("#empty-title").textContent = searchTerm
    ? "No matching appointments" : "Your schedule is ready";
  document.querySelector("#empty-copy").textContent = searchTerm
    ? "Try another patient name or clear your search."
    : "Create your first appointment to start organizing your day.";
  document.querySelector("#empty-create").hidden = Boolean(searchTerm);
  document.querySelector("#list-count").textContent = visible.length;
  document.querySelector("#list-summary").textContent =
    `Showing ${visible.length} of ${appointments.length} appointment${appointments.length === 1 ? "" : "s"}`;
  document.querySelector("#last-updated").textContent =
    `Updated ${timeFormat.format(new Date())}`;
}

async function loadAppointments() {
  document.querySelector("#refresh-button").disabled = true;
  try {
    appointments = await request("/api/v1/appointments");
    document.querySelector(".local-pill").innerHTML = '<span class="local-dot"></span> API CONNECTED';
    notice.hidden = true;
    render();
  } catch (error) {
    announce(`Could not load appointments: ${error.message}`, true);
    document.querySelector(".local-pill").innerHTML = '<span class="local-dot is-offline"></span> API UNAVAILABLE';
    document.querySelector("#last-updated").textContent = "Connection failed";
  } finally {
    document.querySelector("#refresh-button").disabled = false;
  }
}

function openEditor(appointment = null) {
  form.reset();
  document.querySelector("#form-error").hidden = true;
  document.querySelector("#appointment-id").value = appointment?.id ?? "";
  document.querySelector("#patient-name").value = appointment?.patient_name ?? "";
  document.querySelector("#appointment-at").value = appointment
    ? localInputValue(appointment.appointment_at) : "";
  document.querySelector("#appointment-notes").value = appointment?.notes ?? "";
  document.querySelector("#dialog-kicker").textContent = appointment ? "EDIT SESSION" : "NEW SESSION";
  document.querySelector("#dialog-title").textContent = appointment ? "Edit appointment" : "New appointment";
  document.querySelector("#save-appointment").textContent = appointment ? "Save changes" : "Create appointment";
  dialog.showModal();
}

async function deleteAppointment(appointment) {
  if (!window.confirm(`Delete the appointment for ${appointment.patient_name}?`)) return;
  try {
    await request(`/api/v1/appointments/${appointment.id}`, { method: "DELETE" });
    announce("Appointment deleted.");
    await loadAppointments();
  } catch (error) {
    announce(`Could not delete appointment: ${error.message}`, true);
  }
}

document.querySelector("#new-appointment").addEventListener("click", () => openEditor());
document.querySelector("#empty-create").addEventListener("click", () => openEditor());
document.querySelector("#refresh-button").addEventListener("click", loadAppointments);
document.querySelector("#close-dialog").addEventListener("click", () => dialog.close());
document.querySelector("#cancel-dialog").addEventListener("click", () => dialog.close());
search.addEventListener("input", () => {
  searchTerm = search.value.trim().toLowerCase();
  render();
});
document.addEventListener("keydown", (event) => {
  if (event.key === "/" && !["INPUT", "TEXTAREA"].includes(document.activeElement.tagName)) {
    event.preventDefault();
    search.focus();
  }
});

form.addEventListener("submit", async (event) => {
  event.preventDefault();
  const id = document.querySelector("#appointment-id").value;
  const payload = {
    patient_name: document.querySelector("#patient-name").value.trim(),
    appointment_at: new Date(document.querySelector("#appointment-at").value).toISOString(),
    notes: document.querySelector("#appointment-notes").value.trim() || null,
  };
  const save = document.querySelector("#save-appointment");
  const errorBox = document.querySelector("#form-error");
  save.disabled = true;
  try {
    await request(id ? `/api/v1/appointments/${id}` : "/api/v1/appointments", {
      method: id ? "PUT" : "POST",
      body: JSON.stringify(payload),
    });
    dialog.close();
    announce(id ? "Appointment updated." : "Appointment created.");
    await loadAppointments();
  } catch (error) {
    errorBox.textContent = error.message;
    errorBox.hidden = false;
  } finally {
    save.disabled = false;
  }
});

loadAppointments();

