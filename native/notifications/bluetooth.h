#pragma once
#include <QtDBus>
#include <QSettings>
#include <QStandardPaths>
#include <QTimer>

// A private connection ties Pair/Connect to this agent without taking over
// requests made by other programs. Default-agent ownership is opt-in.
class BluetoothAgent : public QObject, protected QDBusContext {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.bluez.Agent1")
    Q_PROPERTY(bool unlocked READ unlocked WRITE setUnlocked NOTIFY changed)
    Q_PROPERTY(bool ready READ ready NOTIFY changed)
    Q_PROPERTY(bool useDefault READ useDefault WRITE setDefault NOTIFY changed)
    Q_PROPERTY(bool defaultGranted READ defaultGranted NOTIFY changed)
    Q_PROPERTY(QString problem READ problem NOTIFY changed)
    Q_PROPERTY(QVariantMap prompt READ prompt NOTIFY promptChanged)
    Q_PROPERTY(QVariantMap preferences READ preferences NOTIFY preferencesChanged)
    const QString path = "/org/daevox/BluetoothAgent";
    const QString connectionName = "daevox-bt-" + QUuid::createUuid().toString(QUuid::WithoutBraces);
    QDBusConnection bus = QDBusConnection::connectToBus(QDBusConnection::SystemBus, connectionName);
    QDBusServiceWatcher watcher;
    QSettings settings{QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation)
                       + "/daevox/bluetooth.ini", QSettings::IniFormat};
    QTimer timeout;
    QString owner, failure, pairing;
    bool safe = false, registered = false, granted = false;
    int generation = 0;
    QVariantMap question;
    QDBusMessage pending;
    static QDBusMessage manager(const QString &method, const QString &object) {
        auto msg = QDBusMessage::createMethodCall("org.bluez", "/org/bluez", "org.bluez.AgentManager1", method);
        msg << QVariant::fromValue(QDBusObjectPath(object));
        if (method == "RegisterAgent") msg << QString("KeyboardDisplay");
        return msg;
    }
    template<class F> void send(const QDBusMessage &msg, F callback, int limit = 5000) {
        auto *call = new QDBusPendingCallWatcher(bus.asyncCall(msg, limit), this);
        connect(call, &QDBusPendingCallWatcher::finished, this, [call,callback] {
            call->deleteLater();
            callback(call->error());
        });
    }
    void reset(const QString &newOwner) {
        ++generation;
        clearPrompt();
        pairing.clear();
        owner = newOwner;
        registered = granted = false;
        failure.clear();
        emit changed();
        if (owner.isEmpty()) return;
        send(manager("RegisterAgent",path), [this, token=generation](const QDBusError &error) {
            if (token != generation) return;
            registered = !error.isValid();
            if (!registered) failure = "Регистрация агента: " + error.name().section('.',-1);
            else if (useDefault()) requestDefault();
            emit changed();
        });
    }
    void requestDefault() {
        send(manager("RequestDefaultAgent",path), [this, token=generation](const QDBusError &error) {
            if (token != generation) return;
            granted = !error.isValid();
            failure = granted ? QString() : "Системный агент: " + error.name().section('.',-1);
            emit changed();
        });
    }
    bool validCaller() {
        if (!calledFromDBus()) return false;
        if (!owner.isEmpty() && message().service() == owner) return true;
        sendErrorReply(QDBusError::AccessDenied,"Only BlueZ may call this agent");
        return false;
    }
    void clearPrompt() {
        timeout.stop();
        pending = {};
        if (question.isEmpty()) return;
        question.clear();
        emit promptChanged();
    }
    void ask(const QDBusObjectPath &device, const QString &kind, const QString &value = {}, int entered = 0) {
        if (!validCaller()) return;
        const bool display = kind.startsWith("display");
        if (!safe || !registered || (!question.isEmpty() &&
            (pending.type() != QDBusMessage::InvalidMessage || question["device"] != device.path()))) {
            sendErrorReply("org.bluez.Error.Rejected","Agent unavailable");
            return;
        }
        if (!display) {
            setDelayedReply(true);
            pending = message();
        }
        question = {{"device",device.path()},{"kind",kind},{"value",value},{"entered",entered}};
        timeout.start(55000);
        emit promptChanged();
    }
    static QString digits(uint code) { return QString::number(code).rightJustified(6,'0'); }
public:
    explicit BluetoothAgent(QObject *parent = nullptr) : QObject(parent) {
        timeout.setSingleShot(true);
        connect(&timeout,&QTimer::timeout,this,&BluetoothAgent::cancel);
        if (!bus.isConnected() || !bus.registerObject(path,this,QDBusConnection::ExportScriptableSlots)) {
            failure = "Агент Bluetooth недоступен";
            return;
        }
        watcher.setConnection(bus);
        watcher.setWatchMode(QDBusServiceWatcher::WatchForOwnerChange);
        connect(&watcher,&QDBusServiceWatcher::serviceOwnerChanged,this,
                [this](const QString &,const QString &,const QString &current) { reset(current); });
        watcher.addWatchedService("org.bluez");
        reset(bus.interface()->serviceOwner("org.bluez").value());
    }
    ~BluetoothAgent() override {
        cancel();
        if (registered) bus.asyncCall(manager("UnregisterAgent",path));
        bus.unregisterObject(path);
        QDBusConnection::disconnectFromBus(connectionName);
    }
    bool unlocked() const { return safe; }
    bool ready() const { return registered; }
    bool defaultGranted() const { return granted; }
    bool useDefault() const { return settings.value("defaultAgent",false).toBool(); }
    QString problem() const { return failure; }
    QVariantMap prompt() const { return question; }
    QVariantMap preferences() const { return settings.value("devices").toMap(); }
    void setUnlocked(bool value) {
        if (safe == value) return;
        safe = value;
        if (!safe) cancel();
        emit changed();
    }
    void setDefault(bool value) {
        if (!safe || !question.isEmpty()) return;
        settings.setValue("defaultAgent",value);
        settings.sync();
        if (registered && value) requestDefault();
        else {
            if (registered) bus.asyncCall(manager("UnregisterAgent",path));
            reset(owner);
        }
        emit changed();
    }
    Q_INVOKABLE void save(const QString &key, bool reconnect, bool output) {
        auto data = preferences();
        if (reconnect || output) data.insert(key,QVariantMap{{"reconnect",reconnect},{"output",output}});
        else data.remove(key);
        settings.setValue("devices",data);
        settings.sync();
        emit preferencesChanged();
    }
    Q_INVOKABLE void cancel() {
        if (pending.type() != QDBusMessage::InvalidMessage)
            bus.send(pending.createErrorReply("org.bluez.Error.Rejected","Declined"));
        const auto device = pairing;
        pairing.clear();
        if (!device.isEmpty())
            bus.asyncCall(QDBusMessage::createMethodCall("org.bluez",device,"org.bluez.Device1","CancelPairing"));
        clearPrompt();
    }
    Q_INVOKABLE void accept(const QString &answer) {
        if (!safe || pending.type() == QDBusMessage::InvalidMessage) return;
        const auto kind = question["kind"].toString();
        QList<QVariant> args;
        if (kind == "pin") {
            if (answer.isEmpty() || answer.size() > 16) return;
            args << answer;
        } else if (kind == "passkey") {
            if (!QRegularExpression("^[0-9]{1,6}$").match(answer).hasMatch()) return;
            args << answer.toUInt();
        }
        bus.send(pending.createReply(args));
        clearPrompt();
    }
    Q_INVOKABLE void perform(const QString &device, const QString &method, const QString &value = {}) {
        if (!device.startsWith("/org/bluez/") || !device.contains("/dev_")) return;
        auto msg = QDBusMessage::createMethodCall("org.bluez",device,"org.bluez.Device1",method);
        if (method == "RemoveDevice") {
            msg = QDBusMessage::createMethodCall("org.bluez",device.section('/',0,-2),"org.bluez.Adapter1",method);
            msg << QVariant::fromValue(QDBusObjectPath(device));
        } else if (method == "Rename") {
            msg = QDBusMessage::createMethodCall("org.bluez",device,"org.freedesktop.DBus.Properties","Set");
            msg << QString("org.bluez.Device1") << QString("Alias") << QVariant::fromValue(QDBusVariant(value));
        } else if (method == "Pair") {
            if (!registered || !safe || !pairing.isEmpty()) {
                emit finished(device,method,"AgentUnavailable");
                return;
            }
            pairing = device;
        } else if (method != "Connect" && method != "Disconnect") return;
        send(msg,[this,device,method,token=generation](const QDBusError &error) {
            if (token != generation) return;
            if (method == "Pair" && pairing == device) pairing.clear();
            emit finished(device,method,error.name().section('.',-1));
        }, method == "Pair" ? 90000 : 20000);
    }
    Q_INVOKABLE void notify(const QString &summary, const QString &body) {
        auto msg = QDBusMessage::createMethodCall("org.freedesktop.Notifications","/org/freedesktop/Notifications",
                                                  "org.freedesktop.Notifications","Notify");
        msg << QString("Bluetooth") << uint(0) << QString("bluetooth") << summary << body.toHtmlEscaped()
            << QStringList{} << QVariantMap{} << int(5000);
        QDBusConnection::sessionBus().asyncCall(msg);
    }
signals:
    void changed();
    void promptChanged();
    void preferencesChanged();
    void finished(QString device, QString method, QString error);
public slots:
    Q_SCRIPTABLE void Release() { if (validCaller()) reset({}); }
    Q_SCRIPTABLE void Cancel() { if (validCaller()) clearPrompt(); }
    Q_SCRIPTABLE QString RequestPinCode(QDBusObjectPath d) { ask(d,"pin"); return {}; }
    Q_SCRIPTABLE uint RequestPasskey(QDBusObjectPath d) { ask(d,"passkey"); return 0; }
    Q_SCRIPTABLE void DisplayPinCode(QDBusObjectPath d, QString pin) { ask(d,"displayPin",pin); }
    Q_SCRIPTABLE void DisplayPasskey(QDBusObjectPath d,uint key,ushort entered) { ask(d,"displayPass",digits(key),entered); }
    Q_SCRIPTABLE void RequestConfirmation(QDBusObjectPath d,uint key) { ask(d,"confirm",digits(key)); }
    Q_SCRIPTABLE void RequestAuthorization(QDBusObjectPath d) { ask(d,"authorize"); }
    Q_SCRIPTABLE void AuthorizeService(QDBusObjectPath d,QString uuid) { ask(d,"service",uuid); }
};
