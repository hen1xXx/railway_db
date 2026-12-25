from flask import Blueprint, render_template, request, redirect, url_for, flash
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
