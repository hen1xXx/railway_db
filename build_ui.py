import os

files = {
    "app/__init__.py": '''from flask import Flask
from config import Config
from app.extensions import db, login_manager


def create_app(config_class=Config):
    app = Flask(__name__)
    app.config.from_object(config_class)

    db.init_app(app)
    login_manager.init_app(app)

    from app import models  # noqa: F401
    from app.blueprints.auth import auth_bp
    from app.blueprints.main import main_bp
    from app.blueprints.dispatcher import dispatcher_bp
    from app.blueprints.admin import admin_bp

    app.register_blueprint(auth_bp)
    app.register_blueprint(main_bp)
    app.register_blueprint(dispatcher_bp)
    app.register_blueprint(admin_bp)

    return app
''',
    "app/blueprints/__init__.py": "",
    "app/blueprints/auth.py": '''from flask import Blueprint, render_template, request, redirect, url_for, flash
from flask_login import login_user, logout_user, login_required
from app.extensions import db
from app.models import User

auth_bp = Blueprint("auth", __name__, url_prefix="/auth")


@auth_bp.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        login_val = request.form["login"].strip()
        pwd_val = request.form["password"].strip()
        user = db.session.scalar(db.select(User).where(User.login == login_val))
        if user and user.check_password(pwd_val):
            login_user(user)
            return redirect(url_for("main.index"))
        flash("Неверный логин или пароль", "danger")
    return render_template("login.html")


@auth_bp.route("/register", methods=["GET", "POST"])
def register():
    if request.method == "POST":
        login_val = request.form["login"].strip()
        full_name = request.form["full_name"].strip()
        pwd_val = request.form["password"].strip()
        if db.session.scalar(db.select(User).where(User.login == login_val)):
            flash("Такой логин уже занят", "warning")
        else:
            user = User(login=login_val, full_name=full_name, role="passenger")
            user.set_password(pwd_val)
            db.session.add(user)
            db.session.commit()
            flash("Регистрация успешна! Войдите в систему.", "success")
            return redirect(url_for("auth.login"))
    return render_template("register.html")


@auth_bp.route("/logout")
@login_required
def logout():
    logout_user()
    return redirect(url_for("auth.login"))
''',
    "app/blueprints/main.py": '''from flask import Blueprint, render_template, request, redirect, url_for, flash
from flask_login import login_required, current_user
from sqlalchemy import text
from app.extensions import db

main_bp = Blueprint("main", __name__)


@main_bp.route("/")
@login_required
def index():
    city_from = request.args.get("city_from", "").strip()
    city_to = request.args.get("city_to", "").strip()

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
        "c_from": city_from, "c_from_like": f"%{city_from}%",
        "c_to": city_to, "c_to_like": f"%{city_to}%"
    }).mappings().all()

    free_seats = db.session.execute(text("""
        SELECT ts.id, ts.trip_id, c.carriage_number, c.carriage_type, ts.seat_number,
               ROUND(
                   (SELECT MAX(rs.distance_km) FROM route_stops rs WHERE rs.route_id = t.route_id)
                   * r.base_tariff_per_km * c.price_coeff, 2
               ) AS calc_price
        FROM trip_seats ts
        JOIN carriages c ON ts.carriage_id = c.id
        JOIN trips t ON ts.trip_id = t.id
        JOIN routes r ON t.route_id = r.id
        WHERE ts.is_occupied = FALSE
        ORDER BY ts.trip_id, c.carriage_number, ts.seat_number;
    """)).mappings().all()

    tickets = db.session.execute(text("""
        SELECT tk.id, p.full_name, p.doc_series_number, r.name AS route_name,
               c.carriage_number, ts.seat_number, tk.price, tk.status
        FROM tickets tk
        JOIN passengers p ON tk.passenger_id = p.id
        JOIN trips t ON tk.trip_id = t.id
        JOIN routes r ON t.route_id = r.id
        JOIN trip_seats ts ON tk.seat_id = ts.id
        JOIN carriages c ON ts.carriage_id = c.id
        ORDER BY tk.id DESC;
    """)).mappings().all()

    return render_template("index.html", trips=trips, free_seats=free_seats, tickets=tickets)


@main_bp.route("/buy", methods=["POST"])
@login_required
def buy_ticket():
    trip_id = int(request.form["trip_id"])
    seat_id = int(request.form["seat_id"])
    full_name = request.form["full_name"].strip()
    doc_num = request.form["doc_series_number"].strip()
    birth_date = request.form["birth_date"]
    price = float(request.form["price"])
    cashier_id = current_user.id if current_user.role in ("cashier", "admin") else None

    try:
        st = db.session.execute(text("""
            SELECT MIN(station_id) AS dep, MAX(station_id) AS arr
            FROM route_stops WHERE route_id = (SELECT route_id FROM trips WHERE id = :tid)
        """), {"tid": trip_id}).mappings().first()

        db.session.execute(text("""
            CALL issue_ticket(:tid, :sid, :fname, :doc, :bdate, :dep, :arr, :price, :cid)
        """), {
            "tid": trip_id, "sid": seat_id, "fname": full_name, "doc": doc_num,
            "bdate": birth_date, "dep": st["dep"], "arr": st["arr"],
            "price": price, "cid": cashier_id
        })
        db.session.commit()
        flash("Билет успешно оформлен и оплачен!", "success")
    except Exception as e:
        db.session.rollback()
        flash(f"Ошибка при оформлении: {e.orig if hasattr(e, 'orig') else e}", "danger")

    return redirect(url_for("main.index"))


@main_bp.route("/return/<int:ticket_id>", methods=["POST"])
@login_required
def return_ticket(ticket_id):
    try:
        db.session.execute(
            text("UPDATE tickets SET status = 'Возвращен' WHERE id = :id"),
            {"id": ticket_id}
        )
        db.session.commit()
        flash(f"Билет №{ticket_id} возвращен, место освобождено триггером.", "warning")
    except Exception as e:
        db.session.rollback()
        flash(f"Ошибка возврата: {e}", "danger")
    return redirect(url_for("main.index"))
''',
    "app/blueprints/dispatcher.py": '''from flask import Blueprint, render_template, request, redirect, url_for, flash
from flask_login import login_required
from sqlalchemy import text
from app.extensions import db
from app.decorators import role_required

dispatcher_bp = Blueprint("dispatcher", __name__, url_prefix="/dispatcher")


@dispatcher_bp.route("/", methods=["GET", "POST"])
@login_required
@role_required("dispatcher", "admin")
def dashboard():
    if request.method == "POST":
        trip_id = int(request.form["trip_id"])
        action = request.form["action"]
        if action == "depart":
            db.session.execute(text(
                "UPDATE trips SET actual_departure = CURRENT_TIMESTAMP, status = 'Отправлен' WHERE id = :id"
            ), {"id": trip_id})
        elif action == "arrive":
            db.session.execute(text(
                "UPDATE trips SET actual_arrival = CURRENT_TIMESTAMP, status = 'Прибыл' WHERE id = :id"
            ), {"id": trip_id})
        elif action == "cancel":
            db.session.execute(text(
                "UPDATE trips SET status = 'Отменен' WHERE id = :id"
            ), {"id": trip_id})
        db.session.commit()
        flash("Статус рейса обновлен.", "info")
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
''',
    "app/blueprints/admin.py": '''from datetime import datetime
from flask import Blueprint, render_template, request, redirect, url_for, flash
from flask_login import login_required
from sqlalchemy import text
from app.extensions import db
from app.decorators import role_required
from app.models import Station, Route, Train, Trip

admin_bp = Blueprint("admin", __name__, url_prefix="/admin")


@admin_bp.route("/directories", methods=["GET", "POST"])
@login_required
@role_required("admin")
def directories():
    if request.method == "POST":
        form_type = request.form["form_type"]
        try:
            if form_type == "station":
                st = Station(
                    esr_code=request.form["esr_code"].strip(),
                    name=request.form["name"].strip(),
                    city=request.form["city"].strip(),
                    region=request.form["region"].strip(),
                )
                db.session.add(st)
            elif form_type == "trip":
                tr = Trip(
                    route_id=int(request.form["route_id"]),
                    train_id=int(request.form["train_id"]),
                    planned_departure=datetime.fromisoformat(request.form["planned_departure"]),
                    planned_arrival=datetime.fromisoformat(request.form["planned_arrival"]),
                )
                db.session.add(tr)
            db.session.commit()
            flash("Запись добавлена! Если создан рейс — места сгенерированы триггером.", "success")
        except Exception as e:
            db.session.rollback()
            flash(f"Ошибка: {e.orig if hasattr(e, 'orig') else e}", "danger")
        return redirect(url_for("admin.directories"))

    stations = db.session.scalars(db.select(Station).order_by(Station.id)).all()
    routes = db.session.scalars(db.select(Route).order_by(Route.id)).all()
    trains = db.session.scalars(db.select(Train).order_by(Train.id)).all()
    return render_template("directories.html", stations=stations, routes=routes, trains=trains)


@admin_bp.route("/reports")
@login_required
@role_required("admin")
def reports():
    stats = db.session.execute(text("""
        SELECT r.route_code, r.name,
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
        GROUP BY r.route_code, r.name
        ORDER BY total_revenue DESC;
    """)).mappings().all()

    return render_template("reports.html", stats=stats)
''',
    "app/templates/base.html": '''<!doctype html>
<html lang="ru">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>АИС «Пассажирские железнодорожные перевозки»</title>
    <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/css/bootstrap.min.css" rel="stylesheet">
</head>
<body class="bg-light">
<nav class="navbar navbar-expand-lg navbar-dark bg-primary mb-4">
    <div class="container">
        <a class="navbar-brand fw-bold" href="{{ url_for('main.index') }}">РЖД | АИС Перевозки</a>
        {% if current_user.is_authenticated %}
        <div class="navbar-nav me-auto">
            <a class="nav-link" href="{{ url_for('main.index') }}">Расписание и билеты</a>
            {% if current_user.role in ['dispatcher', 'admin'] %}
            <a class="nav-link" href="{{ url_for('dispatcher.dashboard') }}">Диспетчерская</a>
            {% endif %}
            {% if current_user.role == 'admin' %}
            <a class="nav-link" href="{{ url_for('admin.directories') }}">Справочники и рейсы</a>
            <a class="nav-link" href="{{ url_for('admin.reports') }}">Отчеты</a>
            {% endif %}
        </div>
        <span class="navbar-text text-white me-3">{{ current_user.full_name }}</span>
        <a href="{{ url_for('auth.logout') }}" class="btn btn-outline-light btn-sm">Выход</a>
        {% endif %}
    </div>
</nav>

<div class="container">
    {% with messages = get_flashed_messages(with_categories=true) %}
        {% for category, message in messages %}
            <div class="alert alert-{{ category }} alert-dismissible fade show">
                {{ message }}
                <button type="button" class="btn-close" data-bs-dismiss="alert"></button>
            </div>
        {% endfor %}
    {% endwith %}
    {% block content %}{% endblock %}
</div>
<script src="https://cdn.jsdelivr.net/npm/bootstrap@5.3.3/dist/js/bootstrap.bundle.min.js"></script>
</body>
</html>
''',
    "app/templates/login.html": '''{% extends "base.html" %}
{% block content %}
<div class="row justify-content-center mt-5">
    <div class="col-md-4">
        <div class="card shadow-sm">
            <div class="card-header bg-primary text-white">Вход в АИС</div>
            <div class="card-body">
                <form method="post">
                    <div class="mb-3">
                        <label class="form-label">Логин</label>
                        <input type="text" name="login" class="form-control" placeholder="admin / cashier / disp / pass" required>
                    </div>
                    <div class="mb-3">
                        <label class="form-label">Пароль</label>
                        <input type="password" name="password" class="form-control" value="1234" required>
                    </div>
                    <button type="submit" class="btn btn-primary w-100 mb-2">Войти</button>
                    <a href="{{ url_for('auth.register') }}" class="btn btn-outline-secondary w-100 btn-sm">Регистрация пассажира</a>
                </form>
            </div>
        </div>
    </div>
</div>
{% endblock %}
''',
    "app/templates/register.html": '''{% extends "base.html" %}
{% block content %}
<div class="row justify-content-center mt-5">
    <div class="col-md-4">
        <div class="card shadow-sm">
            <div class="card-header bg-secondary text-white">Регистрация пассажира</div>
            <div class="card-body">
                <form method="post">
                    <div class="mb-3">
                        <label class="form-label">ФИО</label>
                        <input type="text" name="full_name" class="form-control" required>
                    </div>
                    <div class="mb-3">
                        <label class="form-label">Логин</label>
                        <input type="text" name="login" class="form-control" required>
                    </div>
                    <div class="mb-3">
                        <label class="form-label">Пароль</label>
                        <input type="password" name="password" class="form-control" required>
                    </div>
                    <button type="submit" class="btn btn-success w-100">Создать аккаунт</button>
                </form>
            </div>
        </div>
    </div>
</div>
{% endblock %}
''',
    "app/templates/index.html": '''{% extends "base.html" %}
{% block content %}
<div class="card mb-4 shadow-sm">
    <div class="card-body">
        <form method="get" class="row g-3">
            <div class="col-md-4">
                <input type="text" name="city_from" class="form-control" placeholder="Откуда (например, Оренбург)" value="{{ request.args.get('city_from', '') }}">
            </div>
            <div class="col-md-4">
                <input type="text" name="city_to" class="form-control" placeholder="Куда (например, Москва)" value="{{ request.args.get('city_to', '') }}">
            </div>
            <div class="col-md-4">
                <button type="submit" class="btn btn-primary w-100">Найти рейсы</button>
            </div>
        </form>
    </div>
</div>

<h4>Расписание рейсов</h4>
<table class="table table-bordered table-hover bg-white shadow-sm mb-4">
    <thead class="table-light">
        <tr>
            <th>Поезд</th>
            <th>Категория</th>
            <th>Маршрут</th>
            <th>Отправление</th>
            <th>Прибытие</th>
            <th>Статус</th>
            <th>Свободно мест</th>
            <th>Действие</th>
        </tr>
    </thead>
    <tbody>
        {% for t in trips %}
        <tr>
            <td>{{ t.train_number }}</td>
            <td>{{ t.category }}</td>
            <td>{{ t.route_name }}</td>
            <td>{{ t.planned_departure.strftime('%d.%m.%Y %H:%M') }}</td>
            <td>{{ t.planned_arrival.strftime('%d.%m.%Y %H:%M') }}</td>
            <td>{{ t.status }}</td>
            <td><span class="badge bg-success">{{ t.free_seats }}</span></td>
            <td>
                <button class="btn btn-sm btn-primary" data-bs-toggle="modal" data-bs-target="#buyModal{{ t.id }}">
                    Оформить билет
                </button>
            </td>
        </tr>

        <div class="modal fade" id="buyModal{{ t.id }}" tabindex="-1">
            <div class="modal-dialog">
                <form method="post" action="{{ url_for('main.buy_ticket') }}" class="modal-content">
                    <div class="modal-header">
                        <h5 class="modal-title">Оформление билета — Поезд {{ t.train_number }}</h5>
                        <button type="button" class="btn-close" data-bs-dismiss="modal"></button>
                    </div>
                    <div class="modal-body">
                        <input type="hidden" name="trip_id" value="{{ t.id }}">
                        <div class="mb-2">
                            <label class="form-label">Вагон и место</label>
                            <select name="seat_id" class="form-select" required>
                                {% for s in free_seats if s.trip_id == t.id %}
                                <option value="{{ s.id }}">Вагон №{{ s.carriage_number }} ({{ s.carriage_type }}), место {{ s.seat_number }} — {{ s.calc_price }} ₽</option>
                                {% endfor %}
                            </select>
                        </div>
                        <div class="mb-2">
                            <label class="form-label">ФИО пассажира</label>
                            <input type="text" name="full_name" class="form-control" required>
                        </div>
                        <div class="mb-2">
                            <label class="form-label">Серия и номер документа</label>
                            <input type="text" name="doc_series_number" class="form-control" placeholder="5318 123456" required>
                        </div>
                        <div class="mb-2">
                            <label class="form-label">Дата рождения</label>
                            <input type="date" name="birth_date" class="form-control" value="2002-05-10" required>
                        </div>
                        <div class="mb-2">
                            <label class="form-label">Стоимость к оплате (руб.)</label>
                            <input type="number" step="0.01" name="price" class="form-control" value="3500.00" required>
                        </div>
                    </div>
                    <div class="modal-footer">
                        <button type="submit" class="btn btn-success">Оплатить и оформить</button>
                    </div>
                </form>
            </div>
        </div>
        {% endfor %}
    </tbody>
</table>

<h4>Оформленные билеты</h4>
<table class="table table-bordered bg-white shadow-sm">
    <thead class="table-light">
        <tr>
            <th>№</th>
            <th>Пассажир</th>
            <th>Документ</th>
            <th>Маршрут</th>
            <th>Вагон / Место</th>
            <th>Цена</th>
            <th>Статус</th>
            <th>Возврат</th>
        </tr>
    </thead>
    <tbody>
        {% for tk in tickets %}
        <tr>
            <td>{{ tk.id }}</td>
            <td>{{ tk.full_name }}</td>
            <td>{{ tk.doc_series_number }}</td>
            <td>{{ tk.route_name }}</td>
            <td>Вагон {{ tk.carriage_number }}, место {{ tk.seat_number }}</td>
            <td>{{ tk.price }} ₽</td>
            <td>
                <span class="badge {% if tk.status == 'Оплачен' %}bg-success{% else %}bg-secondary{% endif %}">
                    {{ tk.status }}
                </span>
            </td>
            <td>
                {% if tk.status == 'Оплачен' %}
                <form method="post" action="{{ url_for('main.return_ticket', ticket_id=tk.id) }}">
                    <button type="submit" class="btn btn-sm btn-outline-danger">Вернуть</button>
                </form>
                {% endif %}
            </td>
        </tr>
        {% endfor %}
    </tbody>
</table>
{% endblock %}
''',
    "app/templates/dispatcher.html": '''{% extends "base.html" %}
{% block content %}
<h4>Диспетчерский контроль движения поездов</h4>
<table class="table table-bordered bg-white shadow-sm">
    <thead class="table-light">
        <tr>
            <th>Поезд</th>
            <th>Маршрут</th>
            <th>План отпр.</th>
            <th>Факт отпр.</th>
            <th>Факт приб.</th>
            <th>Статус</th>
            <th>Действия диспетчера</th>
        </tr>
    </thead>
    <tbody>
        {% for t in trips %}
        <tr>
            <td>{{ t.train_number }}</td>
            <td>{{ t.route_name }}</td>
            <td>{{ t.planned_departure.strftime('%d.%m.%Y %H:%M') }}</td>
            <td>{{ t.actual_departure.strftime('%d.%m.%Y %H:%M') if t.actual_departure else '—' }}</td>
            <td>{{ t.actual_arrival.strftime('%d.%m.%Y %H:%M') if t.actual_arrival else '—' }}</td>
            <td><strong>{{ t.status }}</strong></td>
            <td>
                <form method="post" class="d-inline">
                    <input type="hidden" name="trip_id" value="{{ t.id }}">
                    <button name="action" value="depart" class="btn btn-sm btn-success">Отправлен</button>
                    <button name="action" value="arrive" class="btn btn-sm btn-primary">Прибыл</button>
                    <button name="action" value="cancel" class="btn btn-sm btn-danger">Отменить</button>
                </form>
            </td>
        </tr>
        {% endfor %}
    </tbody>
</table>
{% endblock %}
''',
    "app/templates/directories.html": '''{% extends "base.html" %}
{% block content %}
<div class="row g-4 mb-4">
    <div class="col-md-6">
        <div class="card shadow-sm">
            <div class="card-header bg-primary text-white">Добавить станцию</div>
            <div class="card-body">
                <form method="post">
                    <input type="hidden" name="form_type" value="station">
                    <div class="mb-2"><input type="text" name="esr_code" class="form-control" placeholder="Код ЕСР (6 цифр)" required></div>
                    <div class="mb-2"><input type="text" name="name" class="form-control" placeholder="Название станции" required></div>
                    <div class="mb-2"><input type="text" name="city" class="form-control" placeholder="Город" required></div>
                    <div class="mb-2"><input type="text" name="region" class="form-control" placeholder="Регион" required></div>
                    <button type="submit" class="btn btn-primary btn-sm">Сохранить станцию</button>
                </form>
            </div>
        </div>
    </div>

    <div class="col-md-6">
        <div class="card shadow-sm">
            <div class="card-header bg-success text-white">Назначить новый рейс (автогенерация мест)</div>
            <div class="card-body">
                <form method="post">
                    <input type="hidden" name="form_type" value="trip">
                    <div class="mb-2">
                        <label class="form-label">Маршрут</label>
                        <select name="route_id" class="form-select">
                            {% for r in routes %}<option value="{{ r.id }}">{{ r.route_code }} — {{ r.name }}</option>{% endfor %}
                        </select>
                    </div>
                    <div class="mb-2">
                        <label class="form-label">Поезд</label>
                        <select name="train_id" class="form-select">
                            {% for tr in trains %}<option value="{{ tr.id }}">{{ tr.train_number }} ({{ tr.category }})</option>{% endfor %}
                        </select>
                    </div>
                    <div class="mb-2">
                        <label class="form-label">Плановое отправление</label>
                        <input type="datetime-local" name="planned_departure" class="form-control" required>
                    </div>
                    <div class="mb-2">
                        <label class="form-label">Плановое прибытие</label>
                        <input type="datetime-local" name="planned_arrival" class="form-control" required>
                    </div>
                    <button type="submit" class="btn btn-success btn-sm">Создать рейс</button>
                </form>
            </div>
        </div>
    </div>
</div>

<h5>Справочник станций</h5>
<table class="table table-bordered bg-white shadow-sm">
    <thead class="table-light">
        <tr><th>ID</th><th>Код ЕСР</th><th>Станция</th><th>Город</th><th>Регион</th></tr>
    </thead>
    <tbody>
        {% for s in stations %}
        <tr><td>{{ s.id }}</td><td>{{ s.esr_code }}</td><td>{{ s.name }}</td><td>{{ s.city }}</td><td>{{ s.region }}</td></tr>
        {% endfor %}
    </tbody>
</table>
{% endblock %}
''',
    "app/templates/reports.html": '''{% extends "base.html" %}
{% block content %}
<h4>Аналитический отчет по выручке и населенности вагонов</h4>
<table class="table table-bordered bg-white shadow-sm">
    <thead class="table-light">
        <tr>
            <th>Код маршрута</th>
            <th>Направление</th>
            <th>Продано билетов</th>
            <th>Суммарная выручка</th>
            <th>Заполняемость вагонов (%)</th>
        </tr>
    </thead>
    <tbody>
        {% for s in stats %}
        <tr>
            <td>{{ s.route_code }}</td>
            <td>{{ s.name }}</td>
            <td>{{ s.sold_tickets }}</td>
            <td>{{ s.total_revenue }} ₽</td>
            <td>{{ s.occupancy_percent or 0 }}%</td>
        </tr>
        {% endfor %}
    </tbody>
</table>
{% endblock %}
'''
}

for path, content in files.items():
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(content)

print("Все файлы blueprints и templates успешно созданы!")