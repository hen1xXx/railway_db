import os
import re
from datetime import datetime
from io import BytesIO
from flask import Blueprint, render_template, request, redirect, url_for, flash, send_file
from flask_login import login_required
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError
from reportlab.lib import colors
from reportlab.lib.pagesizes import A4, landscape
from reportlab.lib.styles import getSampleStyleSheet
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import SimpleDocTemplate, Paragraph, Spacer, Table, TableStyle
from app.extensions import db
from app.decorators import role_required
from app.models import Station, Route, Train, Trip

admin_bp = Blueprint("admin", __name__, url_prefix="/admin")

HAS_LETTER_RE = re.compile(r"[А-Яа-яЁёA-Za-z]")
STATION_NAME_RE = re.compile(r'^[А-Яа-яЁёA-Za-z0-9\s\-.«»"]+$')
CITY_RE = re.compile(r"^[А-Яа-яЁёA-Za-z\s\-]+$")
REGION_RE = re.compile(r"^[А-Яа-яЁёA-Za-z\s\-.]+$")
TRAIN_CATEGORIES = ("Фирменный", "Скорый", "Скоростной", "Пригородный", "Пассажирский")


def _fetch_report_stats(route_id=None):
    return db.session.execute(text("""
        SELECT r.id, r.route_code, r.name,
               COUNT(tk.id) FILTER (WHERE tk.status IN ('Оплачен', 'Поездка завершена')) AS sold_tickets,
               COALESCE(SUM(tk.price) FILTER (WHERE tk.status IN ('Оплачен', 'Поездка завершена')), 0) AS total_revenue,
               ROUND(
                   100.0 * COUNT(ts.id) FILTER (WHERE ts.is_occupied = TRUE) /
                   NULLIF(COUNT(ts.id), 0), 1
               ) AS occupancy_percent
        FROM routes r
        LEFT JOIN trips t ON r.id = t.route_id
        LEFT JOIN trip_seats ts ON t.id = ts.trip_id
        LEFT JOIN tickets tk ON t.id = tk.trip_id AND tk.seat_id = ts.id
        WHERE (:route_id IS NULL OR r.id = :route_id)
        GROUP BY r.id, r.route_code, r.name
        ORDER BY total_revenue DESC, r.id;
    """), {"route_id": route_id}).mappings().all()


def _register_cyrillic_font():
    font_candidates = [
        r"C:\Windows\Fonts\arial.ttf",
        r"C:\Windows\Fonts\DejaVuSans.ttf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    ]
    for path in font_candidates:
        if os.path.exists(path):
            font_name = "ReportCyrFont"
            if font_name not in pdfmetrics.getRegisteredFontNames():
                pdfmetrics.registerFont(TTFont(font_name, path))
            return font_name
    return "Helvetica"


@admin_bp.route("/directories", methods=["GET", "POST"])
@login_required
@role_required("admin")
def directories():
    if request.method == "POST":
        form_type = request.form.get("form_type", "").strip()
        try:
            if form_type == "station":
                esr_code = request.form.get("esr_code", "").strip()
                name = re.sub(r"\s+", " ", request.form.get("name", "").strip())
                city = re.sub(r"\s+", " ", request.form.get("city", "").strip())
                region = re.sub(r"\s+", " ", request.form.get("region", "").strip())

                if not re.fullmatch(r"\d{6}", esr_code):
                    flash("Ошибка: код ЕСР должен состоять ровно из 6 цифр.", "danger")
                    return redirect(url_for("admin.directories"))

                if not (2 <= len(name) <= 100) or not HAS_LETTER_RE.search(name) or not STATION_NAME_RE.fullmatch(name):
                    flash("Ошибка: некорректное название станции (допустимы буквы, цифры, пробел, дефис, точка и кавычки).", "danger")
                    return redirect(url_for("admin.directories"))

                if not (2 <= len(city) <= 100) or not HAS_LETTER_RE.search(city) or not CITY_RE.fullmatch(city):
                    flash("Ошибка: название города должно содержать от 2 до 100 символов (только буквы, пробел и дефис).", "danger")
                    return redirect(url_for("admin.directories"))

                if not (2 <= len(region) <= 100) or not HAS_LETTER_RE.search(region) or not REGION_RE.fullmatch(region):
                    flash("Ошибка: название региона должно содержать от 2 до 100 символов (только буквы, пробел, дефис и точка).", "danger")
                    return redirect(url_for("admin.directories"))

                existing = db.session.scalar(
                    db.select(Station).where(Station.esr_code == esr_code)
                )
                if existing:
                    flash(f"Ошибка: станция с кодом ЕСР «{esr_code}» уже существует.", "danger")
                    return redirect(url_for("admin.directories"))

                st = Station(
                    esr_code=esr_code,
                    name=name,
                    city=city,
                    region=region,
                )
                db.session.add(st)
                db.session.commit()
                flash("Станция добавлена в справочник.", "success")

            elif form_type == "route":
                route_code = re.sub(r"\s+", "", request.form.get("route_code", "").strip().upper())
                origin_id = request.form.get("origin_station_id", type=int)
                dest_id = request.form.get("destination_station_id", type=int)
                distance_km = request.form.get("distance_km", type=float)
                base_tariff = request.form.get("base_tariff_per_km", type=float)
                custom_name = re.sub(r"\s+", " ", request.form.get("name", "").strip())

                if not re.fullmatch(r"[0-9A-ZА-ЯЁ\-]{2,15}", route_code):
                    flash("Ошибка: некорректный код маршрута (от 2 до 15 символов).", "danger")
                    return redirect(url_for("admin.directories"))

                if not origin_id or not dest_id or origin_id == dest_id:
                    flash("Ошибка: выберите разные станции отправления и назначения.", "danger")
                    return redirect(url_for("admin.directories"))

                if not distance_km or distance_km <= 0:
                    flash("Ошибка: протяжённость маршрута должна быть больше 0 км.", "danger")
                    return redirect(url_for("admin.directories"))

                if not base_tariff or base_tariff <= 0:
                    flash("Ошибка: базовый тариф за км должен быть больше 0.", "danger")
                    return redirect(url_for("admin.directories"))

                origin_st = db.session.get(Station, origin_id)
                dest_st = db.session.get(Station, dest_id)
                if not origin_st or not dest_st:
                    flash("Ошибка: выбранная станция не найдена.", "danger")
                    return redirect(url_for("admin.directories"))

                route_name = custom_name or f"{origin_st.city} — {dest_st.city}"
                route = Route(
                    route_code=route_code,
                    name=route_name,
                    base_tariff_per_km=base_tariff,
                )
                db.session.add(route)
                db.session.flush()

                db.session.execute(text("""
                    INSERT INTO route_stops (route_id, station_id, stop_order, distance_km)
                    VALUES (:rid, :orig_id, 1, 0),
                           (:rid, :dest_id, 2, :dist)
                """), {
                    "rid": route.id,
                    "orig_id": origin_id,
                    "dest_id": dest_id,
                    "dist": distance_km,
                })
                db.session.commit()
                flash(f"Маршрут «{route_code} — {route_name}» создан и доступен для рейсов.", "success")

            elif form_type == "train":
                train_number = re.sub(r"\s+", "", request.form.get("train_number", "").strip().upper())
                category = request.form.get("category", "").strip()

                if not re.fullmatch(r"[0-9A-ZА-ЯЁ\-]{2,15}", train_number):
                    flash("Ошибка: некорректный номер поезда (от 2 до 15 символов).", "danger")
                    return redirect(url_for("admin.directories"))

                if category not in TRAIN_CATEGORIES:
                    flash("Ошибка: выберите корректную категорию поезда.", "danger")
                    return redirect(url_for("admin.directories"))

                existing_train = db.session.scalar(
                    db.select(Train).where(Train.train_number == train_number)
                )
                if existing_train:
                    flash(f"Ошибка: поезд с номером «{train_number}» уже существует.", "danger")
                    return redirect(url_for("admin.directories"))

                tr_obj = Train(train_number=train_number, category=category)
                db.session.add(tr_obj)
                db.session.commit()
                flash(f"Поезд «{train_number} ({category})» добавлен.", "success")

            elif form_type == "trip":
                dep_dt = datetime.fromisoformat(request.form["planned_departure"])
                arr_dt = datetime.fromisoformat(request.form["planned_arrival"])

                if dep_dt <= datetime.now():
                    flash("Ошибка: плановое время отправления не может быть в прошлом!", "danger")
                    return redirect(url_for("admin.directories"))

                if arr_dt <= dep_dt:
                    flash("Ошибка: время прибытия должно быть позже времени отправления!", "danger")
                    return redirect(url_for("admin.directories"))

                tr = Trip(
                    route_id=int(request.form["route_id"]),
                    train_id=int(request.form["train_id"]),
                    planned_departure=dep_dt,
                    planned_arrival=arr_dt,
                )
                db.session.add(tr)
                db.session.commit()
                flash("Запись добавлена! Если создан рейс — места сгенерированы триггером.", "success")
            else:
                flash("Неизвестный тип формы.", "danger")
        except IntegrityError:
            db.session.rollback()
            flash("Ошибка целостности данных: возможно, запись с таким кодом уже существует.", "danger")
        except Exception as e:
            db.session.rollback()
            flash(f"Ошибка: {e.orig if hasattr(e, 'orig') else e}", "danger")
        return redirect(url_for("admin.directories"))

    stations = db.session.scalars(db.select(Station).order_by(Station.id)).all()
    routes = db.session.scalars(db.select(Route).order_by(Route.id)).all()
    trains = db.session.scalars(db.select(Train).order_by(Train.id)).all()
    now_str = datetime.now().strftime("%Y-%m-%dT%H:%M")
    return render_template(
        "directories.html",
        stations=stations,
        routes=routes,
        trains=trains,
        now_str=now_str,
    )


@admin_bp.route("/routes/<int:route_id>/delete", methods=["POST"])
@login_required
@role_required("admin")
def delete_route(route_id):
    route = db.session.get(Route, route_id)
    if not route:
        flash("Маршрут не найден.", "warning")
        return redirect(url_for("admin.directories"))

    trips_count = db.session.scalar(
        text("SELECT COUNT(*) FROM trips WHERE route_id = :rid"),
        {"rid": route_id},
    )
    if trips_count:
        flash(
            f"Нельзя удалить маршрут «{route.route_code}»: к нему уже привязано рейсов — {trips_count}.",
            "danger",
        )
        return redirect(url_for("admin.directories"))

    try:
        db.session.execute(
            text("DELETE FROM route_stops WHERE route_id = :rid"),
            {"rid": route_id},
        )
        db.session.delete(route)
        db.session.commit()
        flash(f"Маршрут «{route.route_code} — {route.name}» удалён.", "success")
    except IntegrityError:
        db.session.rollback()
        flash("Не удалось удалить маршрут: запись используется связанными данными.", "danger")
    except Exception as e:
        db.session.rollback()
        flash(f"Ошибка при удалении маршрута: {e.orig if hasattr(e, 'orig') else e}", "danger")

    return redirect(url_for("admin.directories"))


@admin_bp.route("/trains/<int:train_id>/delete", methods=["POST"])
@login_required
@role_required("admin")
def delete_train(train_id):
    train = db.session.get(Train, train_id)
    if not train:
        flash("Поезд не найден.", "warning")
        return redirect(url_for("admin.directories"))

    trips_count = db.session.scalar(
        text("SELECT COUNT(*) FROM trips WHERE train_id = :tid"),
        {"tid": train_id},
    )
    if trips_count:
        flash(
            f"Нельзя удалить поезд «{train.train_number}»: к нему уже привязано рейсов — {trips_count}.",
            "danger",
        )
        return redirect(url_for("admin.directories"))

    try:
        db.session.delete(train)
        db.session.commit()
        flash(f"Поезд «{train.train_number}» удалён.", "success")
    except IntegrityError:
        db.session.rollback()
        flash("Не удалось удалить поезд: он используется рейсами или вагонами.", "danger")
    except Exception as e:
        db.session.rollback()
        flash(f"Ошибка при удалении поезда: {e.orig if hasattr(e, 'orig') else e}", "danger")

    return redirect(url_for("admin.directories"))


@admin_bp.route("/reports")
@login_required
@role_required("admin")
def reports():
    selected_route_id = request.args.get("route_id", type=int)
    routes = db.session.scalars(db.select(Route).order_by(Route.route_code, Route.id)).all()
    stats = _fetch_report_stats(selected_route_id)
    return render_template(
        "reports.html",
        stats=stats,
        routes=routes,
        selected_route_id=selected_route_id,
    )


@admin_bp.route("/reports/export.pdf")
@login_required
@role_required("admin")
def reports_export_pdf():
    selected_route_id = request.args.get("route_id", type=int)
    stats = _fetch_report_stats(selected_route_id)
    font_name = _register_cyrillic_font()

    buf = BytesIO()
    doc = SimpleDocTemplate(buf, pagesize=landscape(A4), title="Отчёт по направлениям")
    styles = getSampleStyleSheet()
    title_style = styles["Heading1"]
    title_style.fontName = font_name
    meta_style = styles["Normal"]
    meta_style.fontName = font_name

    filter_label = "Все направления"
    if selected_route_id:
        route_obj = db.session.get(Route, selected_route_id)
        if route_obj:
            filter_label = f"{route_obj.route_code} — {route_obj.name}"

    data = [["Код", "Направление", "Продано билетов", "Выручка (₽)", "Загрузка (%)"]]
    total_tickets = 0
    total_revenue = 0
    for row in stats:
        sold = int(row["sold_tickets"] or 0)
        rev = float(row["total_revenue"] or 0)
        occ = f"{row['occupancy_percent']}%" if row["occupancy_percent"] is not None else "—"
        total_tickets += sold
        total_revenue += rev
        data.append([
            str(row["route_code"]),
            str(row["name"]),
            str(sold),
            f"{rev:.2f}",
            occ,
        ])
    data.append(["ИТОГО", "", str(total_tickets), f"{total_revenue:.2f}", ""])

    table = Table(data, repeatRows=1)
    table.setStyle(TableStyle([
        ("FONTNAME", (0, 0), (-1, -1), font_name),
        ("FONTSIZE", (0, 0), (-1, -1), 9),
        ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#0d6efd")),
        ("TEXTCOLOR", (0, 0), (-1, 0), colors.white),
        ("BACKGROUND", (0, -1), (-1, -1), colors.HexColor("#e9ecef")),
        ("GRID", (0, 0), (-1, -1), 0.5, colors.grey),
        ("ALIGN", (2, 1), (-1, -1), "RIGHT"),
        ("PADDING", (0, 0), (-1, -1), 6),
    ]))

    story = [
        Paragraph("Отчёт по направлениям перевозок", title_style),
        Spacer(1, 6),
        Paragraph(f"Фильтр: {filter_label} | Сформировано: {datetime.now().strftime('%d.%m.%Y %H:%M')}", meta_style),
        Spacer(1, 14),
        table,
    ]
    doc.build(story)
    buf.seek(0)

    filename = f"report_route_{selected_route_id}.pdf" if selected_route_id else "report_all_routes.pdf"
    return send_file(buf, mimetype="application/pdf", as_attachment=True, download_name=filename)