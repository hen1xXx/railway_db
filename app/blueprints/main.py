import re
from flask import Blueprint, render_template, request, redirect, url_for, flash
from flask_login import login_required, current_user
from sqlalchemy import text
from app.extensions import db
from app.decorators import role_required

main_bp = Blueprint("main", __name__)

STAFF_ROLES = ("admin", "cashier", "dispatcher")


def _get_cities():
    rows = db.session.execute(text("""
        SELECT DISTINCT city
        FROM stations
        WHERE city IS NOT NULL AND TRIM(city) <> ''
        ORDER BY city;
    """)).scalars().all()
    return [c.strip() for c in rows]


def _load_seat_carriages(trip_id):
    seats = db.session.execute(text("""
        SELECT ts.id, c.carriage_number, c.carriage_type, c.service_class,
               ts.seat_number, ts.is_occupied,
               ROUND(
                   (SELECT MAX(rs.distance_km) FROM route_stops rs WHERE rs.route_id = t.route_id)
                   * r.base_tariff_per_km * c.price_coeff, 2
               ) AS calc_price
        FROM trip_seats ts
        JOIN carriages c ON ts.carriage_id = c.id
        JOIN trips t ON ts.trip_id = t.id
        JOIN routes r ON t.route_id = r.id
        WHERE ts.trip_id = :tid
        ORDER BY c.carriage_number, ts.seat_number;
    """), {"tid": trip_id}).mappings().all()

    carriages = {}
    for s in seats:
        c_num = s["carriage_number"]
        if c_num not in carriages:
            carriages[c_num] = {
                "number": c_num,
                "type": s["carriage_type"],
                "service_class": s["service_class"],
                "price": s["calc_price"],
                "seats": [],
            }
        carriages[c_num]["seats"].append(dict(s))
    return list(carriages.values())


def _load_trip(trip_id):
    return db.session.execute(text("""
        SELECT t.id, tr.train_number, tr.category, r.name AS route_name,
               t.planned_departure, t.planned_arrival, t.status
        FROM trips t
        JOIN trains tr ON t.train_id = tr.id
        JOIN routes r ON t.route_id = r.id
        WHERE t.id = :tid;
    """), {"tid": trip_id}).mappings().first()


@main_bp.route("/")
@login_required
def index():
    city_from = request.args.get("city_from", "").strip()
    city_to = request.args.get("city_to", "").strip()
    ticket_q = request.args.get("ticket_q", "").strip()

    cities = _get_cities()
    city_map = {c.casefold(): c for c in cities}

    city_errors = []
    if city_from and city_from.casefold() not in city_map:
        city_errors.append(f"Город отправления «{city_from}» не найден в справочнике.")
    if city_to and city_to.casefold() not in city_map:
        city_errors.append(f"Город назначения «{city_to}» не найден в справочнике.")
    if city_from and city_to and city_from.casefold() == city_to.casefold():
        city_errors.append("Города отправления и назначения должны различаться.")

    for err in city_errors:
        flash(err, "warning")

    if city_errors:
        trips = []
    else:
        norm_from = city_map.get(city_from.casefold(), "") if city_from else ""
        norm_to = city_map.get(city_to.casefold(), "") if city_to else ""
        trips = db.session.execute(text("""
            SELECT t.id, tr.train_number, tr.category, r.name AS route_name,
                   t.planned_departure, t.planned_arrival, t.status,
                   COUNT(ts.id) FILTER (WHERE ts.is_occupied = FALSE) AS free_seats
            FROM trips t
            JOIN trains tr ON t.train_id = tr.id
            JOIN routes r ON t.route_id = r.id
            LEFT JOIN trip_seats ts ON t.id = ts.trip_id
            WHERE t.status <> 'Отменен'
              AND (:c_from = '' OR r.name ILIKE :c_from_like)
              AND (:c_to = '' OR r.name ILIKE :c_to_like)
            GROUP BY t.id, tr.train_number, tr.category, r.name
            ORDER BY t.planned_departure;
        """), {
            "c_from": norm_from,
            "c_from_like": f"%{norm_from}%",
            "c_to": norm_to,
            "c_to_like": f"%{norm_to}%",
        }).mappings().all()

    if current_user.role in STAFF_ROLES:
        tickets = db.session.execute(text("""
            SELECT tk.id, p.full_name, p.doc_series_number, r.name AS route_name,
                   c.carriage_number, ts.seat_number, tk.price, tk.status,
                   t.status AS trip_status, tk.user_id, u.full_name AS cashier_name
            FROM tickets tk
            JOIN passengers p ON tk.passenger_id = p.id
            JOIN trips t ON tk.trip_id = t.id
            JOIN routes r ON t.route_id = r.id
            JOIN trip_seats ts ON tk.seat_id = ts.id
            JOIN carriages c ON ts.carriage_id = c.id
            LEFT JOIN users u ON tk.cashier_id = u.id
            WHERE (:tq = '' OR p.full_name ILIKE :tq_like OR p.doc_series_number ILIKE :tq_like)
            ORDER BY tk.id DESC;
        """), {"tq": ticket_q, "tq_like": f"%{ticket_q}%"}).mappings().all()
    else:
        tickets = db.session.execute(text("""
            SELECT tk.id, p.full_name, p.doc_series_number, r.name AS route_name,
                   c.carriage_number, ts.seat_number, tk.price, tk.status,
                   t.status AS trip_status, tk.user_id, u.full_name AS cashier_name
            FROM tickets tk
            JOIN passengers p ON tk.passenger_id = p.id
            JOIN trips t ON tk.trip_id = t.id
            JOIN routes r ON t.route_id = r.id
            JOIN trip_seats ts ON tk.seat_id = ts.id
            JOIN carriages c ON ts.carriage_id = c.id
            LEFT JOIN users u ON tk.cashier_id = u.id
            WHERE tk.user_id = :uid
            ORDER BY tk.id DESC;
        """), {"uid": current_user.id}).mappings().all()

    return render_template(
        "index.html",
        trips=trips,
        tickets=tickets,
        cities=cities,
        city_from=city_from,
        city_to=city_to,
        ticket_q=ticket_q,
    )


@main_bp.route("/trip/<int:trip_id>")
@login_required
@role_required("passenger", "cashier", "admin")
def select_seat(trip_id):
    trip = _load_trip(trip_id)
    if not trip or trip["status"] in ("Отменен", "Отправлен", "Прибыл"):
        flash("Продажа билетов на данный рейс закрыта.", "danger")
        return redirect(url_for("main.index"))

    carriages = _load_seat_carriages(trip_id)
    return render_template(
        "select_seat.html",
        trip=trip,
        carriages=carriages,
        selected_seat_id=None,
        form_data={},
    )


@main_bp.route("/buy", methods=["POST"])
@login_required
@role_required("passenger", "cashier", "admin")
def buy_ticket():
    raw_trip_id = request.form.get("trip_id", "").strip()
    raw_seat_id = request.form.get("seat_id", "").strip()
    raw_price = request.form.get("price", "").strip()

    full_name = re.sub(r"\s+", " ", request.form.get("full_name", "")).strip()
    doc_num = request.form.get("doc_series_number", "").strip()
    birth_date = request.form.get("birth_date", "").strip()

    form_data = {
        "seat_id": raw_seat_id,
        "price": raw_price,
        "full_name": full_name,
        "doc_series_number": doc_num,
        "birth_date": birth_date,
    }

    try:
        trip_id = int(raw_trip_id)
        seat_id = int(raw_seat_id)
        price = float(raw_price)
    except (ValueError, TypeError):
        flash("Некорректные параметры оформления билета (проверьте выбор места).", "danger")
        if raw_trip_id.isdigit():
            trip = _load_trip(int(raw_trip_id))
            if trip:
                return render_template(
                    "select_seat.html",
                    trip=trip,
                    carriages=_load_seat_carriages(trip["id"]),
                    selected_seat_id=None,
                    form_data=form_data,
                )
        return redirect(url_for("main.index"))

    trip = _load_trip(trip_id)
    if not trip or trip["status"] not in ("По расписанию", "Задержан"):
        flash("Невозможно оформить билет: рейс уже отправлен, прибыл или отменен.", "danger")
        return redirect(url_for("main.index"))

    validation_error = None
    if not re.fullmatch(r"[А-ЯЁа-яё\-]+(?:\s+[А-ЯЁа-яё\-]+)+", full_name):
        validation_error = "Ошибка валидации: ФИО должно содержать минимум два слова только из кириллических букв."
    elif not re.fullmatch(r"\d{4}\s\d{6}", doc_num):
        validation_error = "Ошибка валидации: документ должен содержать 4 цифры серии и 6 цифр номера (формат: 0000 000000)."
    elif not birth_date:
        validation_error = "Ошибка валидации: укажите дату рождения."

    if validation_error:
        flash(validation_error, "danger")
        return render_template(
            "select_seat.html",
            trip=trip,
            carriages=_load_seat_carriages(trip_id),
            selected_seat_id=seat_id,
            form_data=form_data,
        )

    if current_user.role == "passenger":
        user_id = current_user.id
        cashier_id = None
    else:
        user_id = None
        cashier_id = current_user.id

    try:
        st = db.session.execute(text("""
            SELECT MIN(station_id) AS dep, MAX(station_id) AS arr
            FROM route_stops WHERE route_id = (SELECT route_id FROM trips WHERE id = :tid)
        """), {"tid": trip_id}).mappings().first()

        db.session.execute(text("""
            CALL issue_ticket(:tid, :sid, :fname, :doc, :bdate, :dep, :arr, :price, :cid, :uid)
        """), {
            "tid": trip_id,
            "sid": seat_id,
            "fname": full_name,
            "doc": doc_num,
            "bdate": birth_date,
            "dep": st["dep"],
            "arr": st["arr"],
            "price": price,
            "cid": cashier_id,
            "uid": user_id,
        })
        db.session.commit()
        flash("Билет успешно оформлен и оплачен!", "success")
        return redirect(url_for("main.index"))
    except Exception as e:
        db.session.rollback()
        flash(f"Ошибка при оформлении: {e.orig if hasattr(e, 'orig') else e}", "danger")
        return render_template(
            "select_seat.html",
            trip=trip,
            carriages=_load_seat_carriages(trip_id),
            selected_seat_id=seat_id,
            form_data=form_data,
        )


@main_bp.route("/return/<int:ticket_id>", methods=["POST"])
@login_required
@role_required("passenger", "cashier", "admin")
def return_ticket(ticket_id):
    ticket = db.session.execute(text("""
        SELECT tk.id, tk.status, tk.user_id, tk.seat_id, t.status AS trip_status
        FROM tickets tk
        JOIN trips t ON tk.trip_id = t.id
        WHERE tk.id = :id
    """), {"id": ticket_id}).mappings().first()

    if not ticket:
        flash("Билет не найден.", "danger")
        return redirect(url_for("main.index"))

    if current_user.role not in STAFF_ROLES:
        if ticket["user_id"] is None or ticket["user_id"] != current_user.id:
            flash("Отказано в доступе: вы можете оформить возврат только собственного билета!", "danger")
            return redirect(url_for("main.index"))

    if ticket["status"] != "Оплачен":
        flash("Возврат невозможен: билет уже возвращен или не оплачен.", "warning")
        return redirect(url_for("main.index"))

    allowed_trip_statuses = (
        ("По расписанию", "Задержан", "Отменен")
        if current_user.role == "admin"
        else ("По расписанию", "Задержан")
    )
    if ticket["trip_status"] not in allowed_trip_statuses:
        flash(f"Возврат невозможен: рейс находится в статусе «{ticket['trip_status']}».", "danger")
        return redirect(url_for("main.index"))

    try:
        updated = db.session.execute(text("""
            UPDATE tickets
            SET status = 'Возвращен'
            WHERE id = :id AND status = 'Оплачен'
            RETURNING seat_id
        """), {"id": ticket_id}).mappings().first()

        if not updated:
            db.session.rollback()
            flash("Возврат невозможен: статус билета уже изменился.", "warning")
            return redirect(url_for("main.index"))

        db.session.commit()
        flash(f"Билет №{ticket_id} успешно возвращен, место освобождено.", "warning")
    except Exception as e:
        db.session.rollback()
        flash(f"Ошибка возврата: {e.orig if hasattr(e, 'orig') else e}", "danger")

    return redirect(url_for("main.index"))
