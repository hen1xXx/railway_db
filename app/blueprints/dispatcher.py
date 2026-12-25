from flask import Blueprint, render_template, request, redirect, url_for, flash
from flask_login import login_required
from sqlalchemy import text
from app.extensions import db
from app.decorators import role_required

dispatcher_bp = Blueprint("dispatcher", __name__, url_prefix="/dispatcher")


@dispatcher_bp.route("/", methods=["GET", "POST"])
@login_required
@role_required("dispatcher")
def dashboard():
    if request.method == "POST":
        trip_id = int(request.form["trip_id"])
        action = request.form["action"]

        current_status = db.session.scalar(
            text("SELECT status FROM trips WHERE id = :id"), {"id": trip_id}
        )

        if action == "depart":
            if current_status not in ("По расписанию", "Задержан"):
                flash("Отправить можно только рейс со статусом «По расписанию» или «Задержан».", "danger")
            else:
                db.session.execute(text(
                    "UPDATE trips SET actual_departure = CURRENT_TIMESTAMP, status = 'Отправлен' WHERE id = :id"
                ), {"id": trip_id})
                db.session.commit()
                flash("Отправление рейса зафиксировано.", "success")

        elif action == "arrive":
            if current_status != "Отправлен":
                flash("Зафиксировать прибытие можно только для отправленного рейса.", "danger")
            else:
                db.session.execute(text(
                    "UPDATE trips SET actual_arrival = CURRENT_TIMESTAMP, status = 'Прибыл' WHERE id = :id"
                ), {"id": trip_id})
                db.session.commit()
                flash("Прибытие рейса зафиксировано.", "success")

        elif action == "cancel":
            if current_status in ("Отправлен", "Прибыл", "Отменен"):
                flash(f"Невозможно отменить рейс со статусом «{current_status}»!", "danger")
            else:
                db.session.execute(text(
                    "UPDATE trips SET status = 'Отменен' WHERE id = :id"
                ), {"id": trip_id})
                db.session.commit()
                flash("Рейс отменен.", "warning")

        return redirect(url_for("dispatcher.dashboard"))

    trips = db.session.execute(text("""
        SELECT t.id, tr.train_number, r.name AS route_name,
               t.planned_departure, t.actual_departure, t.actual_arrival, t.status
        FROM trips t
        JOIN trains tr ON t.train_id = tr.id
        JOIN routes r ON t.route_id = r.id
        ORDER BY t.id;
    """)).mappings().all()

    return render_template("dispatcher.html", trips=trips)
