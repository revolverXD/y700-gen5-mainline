// SPDX-License-Identifier: GPL-2.0-or-later
#include "kcm_y700tools.h"

#include <KPluginFactory>
#include <QClipboard>
#include <QGuiApplication>
#include <QTimer>
#include <QDir>
#include <QFile>
#include <QFileDevice>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QSysInfo>
#include <QVariantMap>

namespace {

QString readSysfsText(const QString &path, const QString &fallback = QString())
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return fallback;
    }
    return QString::fromUtf8(file.readAll()).trimmed();
}

int readSysfsInt(const QString &path, int fallback = 0)
{
    bool ok = false;
    const int val = readSysfsText(path).toInt(&ok);
    return ok ? val : fallback;
}

QString expandTildePath(const QString &raw)
{
    QString p = raw.trimmed();
    p.remove(QLatin1Char('\n'));
    p.remove(QLatin1Char('\r'));
    if (p == QLatin1String("~")) {
        return QDir::homePath();
    }
    if (p.startsWith(QLatin1String("~/"))) {
        return QDir::homePath() + QLatin1Char('/') + p.mid(2);
    }
    return p;
}

QString escapeSystemdEnvValue(const QString &raw)
{
    QString clean = raw;
    clean.remove(QLatin1Char('\n'));
    clean.remove(QLatin1Char('\r'));
    if (clean.isEmpty()) {
        return QStringLiteral("\"\"");
    }
    bool needsQuote = false;
    for (const QChar ch : clean) {
        if (ch.isSpace() || ch == QLatin1Char('"') || ch == QLatin1Char('\\') ||
            ch == QLatin1Char('\'') || ch == QLatin1Char('#') || ch == QLatin1Char(';')) {
            needsQuote = true;
            break;
        }
    }
    if (!needsQuote) {
        return clean;
    }
    clean.replace(QLatin1Char('\\'), QStringLiteral("\\\\"));
    clean.replace(QLatin1Char('"'), QStringLiteral("\\\""));
    return QLatin1Char('"') + clean + QLatin1Char('"');
}

QString unescapeSystemdEnvValue(const QString &raw)
{
    QString v = raw.trimmed();
    if (v.size() >= 2 && v.startsWith(QLatin1Char('"')) && v.endsWith(QLatin1Char('"'))) {
        v = v.mid(1, v.size() - 2);
        QString out;
        out.reserve(v.size());
        for (int i = 0; i < v.size(); ++i) {
            if (v.at(i) == QLatin1Char('\\') && i + 1 < v.size()) {
                ++i;
            }
            out.append(v.at(i));
        }
        return out;
    }
    if (v.size() >= 2 && v.startsWith(QLatin1Char('\'')) && v.endsWith(QLatin1Char('\''))) {
        return v.mid(1, v.size() - 2);
    }
    return v;
}

bool hasModelOverrideFlag(const QString &extraArgs)
{
    static const QRegularExpression re(
        QStringLiteral("(?:^|\\s)(?:-m|--model|-hf|-hfr|--hf-repo|--models-dir)(?:=|\\s|$)"));
    return re.match(extraArgs).hasMatch();
}

QString pickChoice(const QString &val, const QStringList &allowed, const QString &fallback)
{
    const QString cleaned = val.trimmed().toLower();
    return allowed.contains(cleaned) ? cleaned : fallback;
}

} // namespace

KcmY700Tools::KcmY700Tools(QObject *parent, const KPluginMetaData &metaData)
    : KQuickConfigModule(parent, metaData)
    , m_llmModelsDir(QDir::homePath() + QStringLiteral("/models"))
{
    consumeInitialTab(&m_initialTab, &m_initialSubTab);
    m_flashMaxBrightness = qMax(1, readSysfsInt(QStringLiteral("/sys/class/leds/white:flash/max_brightness"), 255));
    setButtons(KQuickConfigModule::NoAdditionalButton);
    refreshBattery();
    refreshPlugConfig();
    refreshPerf();
    refreshDisplaySensors();
    refreshAudio();
    refreshHardware();
    refreshLedRing();
    refreshNpu();
    refreshServices();
    refreshCompat();
    refreshDsp();

    const QString stateDir = qEnvironmentVariable(
        "XDG_STATE_HOME", QDir::homePath() + QStringLiteral("/.local/state"));
    const QString stateFile = stateDir + QStringLiteral("/y700-sound-mode");
    const QString presetsDir = dspPresetsDir();
    QDir().mkpath(stateDir);
    QDir().mkpath(presetsDir);
    if (!QFile::exists(stateFile)) {
        QFile f(stateFile);
        if (f.open(QIODevice::WriteOnly | QIODevice::Text)) {
            f.write("Off\n");
        }
    }
    m_dspWatcher.addPath(stateFile);
    m_dspWatcher.addPath(presetsDir);
    auto onDspFsChanged = [this, stateFile]() {
        if (QFile::exists(stateFile) && !m_dspWatcher.files().contains(stateFile)) {
            m_dspWatcher.addPath(stateFile);
        }
        if (!m_dspBusy) {
            refreshDsp();
        }
    };
    connect(&m_dspWatcher, &QFileSystemWatcher::fileChanged, this, onDspFsChanged);
    connect(&m_dspWatcher, &QFileSystemWatcher::directoryChanged, this, onDspFsChanged);
}

void KcmY700Tools::consumeInitialTab(int *mainTab, int *subTab)
{
    *mainTab = 0;
    *subTab = 0;
    const QString runtimeDir = qEnvironmentVariable("XDG_RUNTIME_DIR", QStringLiteral("/tmp"));
    const QString hintPath = runtimeDir + QStringLiteral("/y700-tools-tab");
    QFile file(hintPath);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return;
    }
    const QString val = QString::fromUtf8(file.readAll()).trimmed().toLower();
    file.close();
    file.remove();

    if (val == QLatin1String("bypass") || val == QLatin1String("charge") || val == QLatin1String("power")) {
        *mainTab = 0; *subTab = 0;
    } else if (val == QLatin1String("perf") || val == QLatin1String("thermal")) {
        *mainTab = 0; *subTab = 1;
    } else if (val == QLatin1String("battmon") || val == QLatin1String("battery") || val == QLatin1String("drain")) {
        *mainTab = 0; *subTab = 2;
    } else if (val == QLatin1String("display") || val == QLatin1String("refresh")) {
        *mainTab = 1; *subTab = 0;
    } else if (val == QLatin1String("sensors") || val == QLatin1String("gyro") || val == QLatin1String("lid")) {
        *mainTab = 1; *subTab = 1;
    } else if (val == QLatin1String("a2dp") || val == QLatin1String("audio")) {
        *mainTab = 2; *subTab = 0;
    } else if (val == QLatin1String("auracast")) {
        *mainTab = 2; *subTab = 1;
    } else if (val == QLatin1String("speakers")) {
        *mainTab = 2; *subTab = 2;
    } else if (val == QLatin1String("sound") || val == QLatin1String("dsp") || val == QLatin1String("eq")) {
        *mainTab = 3; *subTab = 0;
    } else if (val == QLatin1String("hardware") || val == QLatin1String("torch") || val == QLatin1String("haptics")) {
        *mainTab = 4; *subTab = 0;
    } else if (val == QLatin1String("usbc") || val == QLatin1String("system")) {
        *mainTab = 4; *subTab = 1;
    } else if (val == QLatin1String("ledring") || val == QLatin1String("rgb") || val == QLatin1String("ring")) {
        *mainTab = 4; *subTab = 2;
    } else if (val == QLatin1String("npu") || val == QLatin1String("llm") || val == QLatin1String("ai")) {
        *mainTab = 5; *subTab = 0;
    } else if (val == QLatin1String("droidloom") || val == QLatin1String("waydroid") || val == QLatin1String("android")) {
        *mainTab = 5; *subTab = 1;
    } else if (val == QLatin1String("services")) {
        *mainTab = 5; *subTab = 2;
    } else if (val == QLatin1String("privacy")) {
        *mainTab = 6; *subTab = 0;
    }
}

QString KcmY700Tools::plugConfigFilePath()
{
    const QString cfgHome = qEnvironmentVariable(
        "XDG_CONFIG_HOME",
        QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation));
    return cfgHome + QStringLiteral("/y700/plug-automation.json");
}

QString KcmY700Tools::wireplumberConfDir()
{
    const QString cfgHome = qEnvironmentVariable(
        "XDG_CONFIG_HOME",
        QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation));
    return cfgHome + QStringLiteral("/wireplumber/wireplumber.conf.d");
}

QString KcmY700Tools::llmEnvFilePath()
{
    const QString cfgHome = qEnvironmentVariable(
        "XDG_CONFIG_HOME",
        QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation));
    return cfgHome + QStringLiteral("/y700/llm-server.env");
}

void KcmY700Tools::refreshBattery()
{
    QProcess proc;
    proc.start(QStringLiteral("/usr/local/bin/y700-charge-bypass"), {QStringLiteral("status")});
    proc.waitForFinished(3000);
    const QString out = QString::fromUtf8(proc.readAllStandardOutput());
    QMap<QString, QString> kv;
    for (const QString &line : out.split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
        const int eq = line.indexOf(QLatin1Char('='));
        if (eq > 0) {
            kv.insert(line.left(eq).trimmed(), line.mid(eq + 1).trimmed());
        }
    }

    m_bypassOn = (kv.value(QStringLiteral("bypass")) == QLatin1String("ON"));
    m_chargeLimit = kv.value(QStringLiteral("limit"), QStringLiteral("100")).toInt();

    const QString cap = kv.value(QStringLiteral("capacity"), QStringLiteral("?"));
    const QString status = kv.value(QStringLiteral("status"), QStringLiteral("Unknown"));
    const int batCurrMa = kv.value(QStringLiteral("current_ma"), QStringLiteral("0")).toInt();

    if (batCurrMa > 0) {
        m_batteryText = QStringLiteral("%1% (%2) · +%3 mA").arg(cap, status).arg(batCurrMa);
    } else {
        m_batteryText = QStringLiteral("%1% (%2) · %3 mA").arg(cap, status).arg(batCurrMa);
    }

    const int usbOnline = kv.value(QStringLiteral("usb_online"), QStringLiteral("0")).toInt();
    if (usbOnline) {
        const double usbVolt = kv.value(QStringLiteral("usb_voltage_mv"), QStringLiteral("0")).toDouble() / 1000.0;
        const int usbCurrMa = kv.value(QStringLiteral("usb_current_ma"), QStringLiteral("0")).toInt();
        m_usbText = QStringLiteral("Online · %1 V · %2 mA")
                        .arg(QString::number(usbVolt, 'f', 2))
                        .arg(usbCurrMa);
    } else {
        m_usbText = QStringLiteral("Unplugged");
    }

    Q_EMIT batteryChanged();
}

void KcmY700Tools::refreshBattMon()
{
    if (m_battMonBusy) {
        return;
    }
    m_battMonBusy = true;
    m_battMonError.clear();
    Q_EMIT battMonChanged();

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus exitStatus) {
        const QByteArray out = proc->readAllStandardOutput();
        const QString err = QString::fromUtf8(proc->readAllStandardError()).trimmed();
        proc->deleteLater();
        m_battMonBusy = false;

        if (exitStatus != QProcess::NormalExit || exitCode != 0) {
            m_battMonError = err.isEmpty() ? QStringLiteral("y700-battmon exited with code %1").arg(exitCode) : err;
            Q_EMIT battMonChanged();
            return;
        }
        QJsonParseError pe;
        const QJsonDocument doc = QJsonDocument::fromJson(out, &pe);
        if (pe.error != QJsonParseError::NoError || !doc.isObject()) {
            m_battMonError = QStringLiteral("Invalid JSON from y700-battmon: %1").arg(pe.errorString());
            Q_EMIT battMonChanged();
            return;
        }
        m_battMon = doc.object().toVariantMap();
        Q_EMIT battMonChanged();
    });
    proc->start(QStringLiteral("/usr/local/bin/y700-battmon"),
                {QStringLiteral("report"), QStringLiteral("--json")});
}

void KcmY700Tools::setBypass(bool enable)
{
    QProcess proc;
    proc.start(QStringLiteral("/usr/local/bin/y700-charge-bypass"),
               {enable ? QStringLiteral("on") : QStringLiteral("off")});
    if (!proc.waitForFinished(5000) || proc.exitCode() != 0) {
        const QString err = QString::fromUtf8(proc.readAllStandardError() + proc.readAllStandardOutput()).trimmed();
        m_bypassError = err.isEmpty() ? QStringLiteral("Failed to toggle charge bypass.") : err;
    } else {
        m_bypassError.clear();
    }
    Q_EMIT bypassErrorChanged();
    refreshBattery();
}

void KcmY700Tools::setChargeLimit(int pct)
{
    QProcess proc;
    proc.start(QStringLiteral("/usr/local/bin/y700-charge-bypass"),
               {QStringLiteral("limit"), QString::number(pct)});
    if (!proc.waitForFinished(5000) || proc.exitCode() != 0) {
        const QString err = QString::fromUtf8(proc.readAllStandardError() + proc.readAllStandardOutput()).trimmed();
        m_bypassError = err.isEmpty() ? QStringLiteral("Failed to set charge limit.") : err;
    } else {
        m_bypassError.clear();
    }
    Q_EMIT bypassErrorChanged();
    refreshBattery();
}

void KcmY700Tools::refreshAudio()
{
    const QString confDir = wireplumberConfDir();
    m_a2dpOn = QFile::exists(confDir + QStringLiteral("/98-y700-bt-audio-send.conf"));
    const QString y700Cfg = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation)
                            + QStringLiteral("/y700/bt-audio-no-resume");
    m_btAutoReconnectOn = !QFile::exists(y700Cfg);
    m_auracastOn = QFile::exists(confDir + QStringLiteral("/99-y700-auracast.conf"));
    Q_EMIT audioChanged();

    auto *wpProc = new QProcess(this);
    connect(wpProc, &QProcess::finished, this, [this, wpProc](int exitCode, QProcess::ExitStatus) {
        if (exitCode == 0) {
            const QString out = QString::fromUtf8(wpProc->readAllStandardOutput());
            bool inSinks = false;
            QString sinkFound;
            for (const QString &line : out.split(QLatin1Char('\n'))) {
                if (line.contains(QLatin1String("Sinks:"))) {
                    inSinks = true;
                    continue;
                }
                if (inSinks) {
                    if (line.contains(QLatin1String("Sources:")) || line.trimmed().isEmpty()) {
                        break;
                    }
                    const int star = line.indexOf(QLatin1Char('*'));
                    if (star >= 0) {
                        sinkFound = line.mid(star + 1).trimmed();
                        break;
                    }
                }
            }
            m_activeSink = sinkFound.isEmpty() ? QStringLiteral("(none)") : sinkFound;
        } else {
            m_activeSink = QStringLiteral("(unavailable)");
        }
        Q_EMIT audioChanged();
        wpProc->deleteLater();
    });
    wpProc->start(QStringLiteral("wpctl"), {QStringLiteral("status")});

    auto *btProc = new QProcess(this);
    connect(btProc, &QProcess::finished, this, [this, btProc](int exitCode, QProcess::ExitStatus) {
        QVariantList targets;
        if (exitCode == 0) {
            const QString out = QString::fromUtf8(btProc->readAllStandardOutput());
            for (const QString &line : out.split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
                const QStringList parts = line.split(QLatin1Char('\t'));
                if (parts.size() >= 4) {
                    const QString mac = parts.at(0);
                    const QString name = parts.at(1);
                    const QString conn = (parts.at(3) == QLatin1String("yes"))
                        ? QStringLiteral(" [Connected]")
                        : QString();
                    QVariantMap entry;
                    entry.insert(QStringLiteral("mac"), mac);
                    entry.insert(QStringLiteral("label"), QStringLiteral("%1 (%2)%3").arg(name, mac, conn));
                    targets.append(entry);
                }
            }
        }
        if (targets.isEmpty()) {
            QVariantMap entry;
            entry.insert(QStringLiteral("mac"), QString());
            entry.insert(QStringLiteral("label"), QStringLiteral("(None — toggle mode only)"));
            targets.append(entry);
        }
        m_a2dpTargets = targets;
        Q_EMIT audioChanged();
        QString defaultMac;
        for (const QVariant &v : targets) {
            const QVariantMap m = v.toMap();
            const QString mac = m.value(QStringLiteral("mac")).toString();
            const QString lbl = m.value(QStringLiteral("label")).toString();
            if (!mac.isEmpty() && lbl.contains(QLatin1String("[Connected]"))) {
                defaultMac = mac;
                break;
            }
            if (defaultMac.isEmpty() && !mac.isEmpty()) {
                defaultMac = mac;
            }
        }
        refreshA2dpCodecs(defaultMac);
        btProc->deleteLater();
    });
    btProc->start(QStringLiteral("/usr/local/bin/y700-bt-audio-send"), {QStringLiteral("list-targets")});
}

void KcmY700Tools::runAudioAction(const QStringList &args, bool isA2dp)
{
    if ((isA2dp && m_a2dpBusy) || (!isA2dp && m_auracastBusy)) {
        return;
    }
    if (isA2dp) {
        m_a2dpBusy = true;
        m_a2dpError.clear();
        Q_EMIT a2dpBusyChanged();
        Q_EMIT a2dpErrorChanged();
    } else {
        m_auracastBusy = true;
        m_auracastError.clear();
        Q_EMIT auracastBusyChanged();
        Q_EMIT auracastErrorChanged();
    }

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc, isA2dp](int exitCode, QProcess::ExitStatus) {
        const QString err = QString::fromUtf8(proc->readAllStandardError() + proc->readAllStandardOutput()).trimmed();
        if (isA2dp) {
            m_a2dpBusy = false;
            m_a2dpError = (exitCode == 0) ? QString() : (err.isEmpty() ? QStringLiteral("Command failed.") : err);
            Q_EMIT a2dpBusyChanged();
            Q_EMIT a2dpErrorChanged();
        } else {
            m_auracastBusy = false;
            m_auracastError = (exitCode == 0) ? QString() : (err.isEmpty() ? QStringLiteral("Command failed.") : err);
            Q_EMIT auracastBusyChanged();
            Q_EMIT auracastErrorChanged();
        }
        refreshAudio();
        proc->deleteLater();
    });

    const QString exe = isA2dp
        ? QStringLiteral("/usr/local/bin/y700-bt-audio-send")
        : QStringLiteral("/usr/local/bin/y700-auracast");
    proc->start(exe, args);
}

void KcmY700Tools::setA2dp(bool enable, const QString &mac, bool autoConnect)
{
    QStringList args{enable ? QStringLiteral("start") : QStringLiteral("stop")};
    if (autoConnect && !mac.isEmpty()) {
        args << QStringLiteral("--device") << mac;
    }
    runAudioAction(args, true);
}

void KcmY700Tools::reconnectA2dp(const QString &mac)
{
    if (!mac.isEmpty()) {
        runAudioAction({QStringLiteral("reconnect"), mac}, true);
    }
}

void KcmY700Tools::refreshA2dpCodecs(const QString &mac)
{
    const QString cleanMac = mac.trimmed();
    if (cleanMac.isEmpty()) {
        m_a2dpCodecs.clear();
        m_a2dpActiveCodec.clear();
        Q_EMIT audioChanged();
        return;
    }

    QString cardName = QStringLiteral("bluez_card.") + cleanMac;
    cardName.replace(QLatin1Char(':'), QLatin1Char('_'));

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc, cardName](int exitCode, QProcess::ExitStatus) {
        QVariantList codecs;
        QString activeProfile;
        if (exitCode == 0) {
            const QString out = QString::fromUtf8(proc->readAllStandardOutput());
            bool inCard = false;
            bool inProfiles = false;
            static const QRegularExpression profRe(
                QStringLiteral("^\\s+(a2dp-sink[^:]*):\\s+(.+?)\\s+\\(sinks:.*available:\\s+yes\\)"));
            static const QRegularExpression codecRe(QStringLiteral("codec\\s+([^\\)]+)\\)"));

            for (const QString &line : out.split(QLatin1Char('\n'))) {
                const QString trimmed = line.trimmed();
                if (trimmed.startsWith(QLatin1String("Name: "))) {
                    inCard = (trimmed.mid(6).trimmed() == cardName);
                    inProfiles = false;
                    continue;
                }
                if (!inCard) {
                    continue;
                }
                if (trimmed == QLatin1String("Profiles:")) {
                    inProfiles = true;
                    continue;
                }
                if (trimmed.startsWith(QLatin1String("Active Profile:"))) {
                    inProfiles = false;
                    activeProfile = trimmed.mid(15).trimmed();
                    break;
                }
                if (inProfiles) {
                    const QRegularExpressionMatch m = profRe.match(line);
                    if (m.hasMatch()) {
                        const QString prof = m.captured(1).trimmed();
                        const QString desc = m.captured(2).trimmed();
                        QString label = desc;
                        const QRegularExpressionMatch cm = codecRe.match(desc);
                        if (cm.hasMatch()) {
                            label = cm.captured(1).trimmed();
                        }
                        QVariantMap entry;
                        entry.insert(QStringLiteral("profile"), prof);
                        entry.insert(QStringLiteral("label"), label);
                        codecs.append(entry);
                    }
                }
            }
        }
        m_a2dpCodecs = codecs;
        m_a2dpActiveCodec = activeProfile;
        Q_EMIT audioChanged();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("pactl"), {QStringLiteral("list"), QStringLiteral("cards")});
}

void KcmY700Tools::setA2dpCodec(const QString &mac, const QString &profile)
{
    const QString cleanMac = mac.trimmed();
    const QString cleanProf = profile.trimmed();
    if (cleanMac.isEmpty() || cleanProf.isEmpty() || m_a2dpBusy) {
        return;
    }

    QString cardName = QStringLiteral("bluez_card.") + cleanMac;
    cardName.replace(QLatin1Char(':'), QLatin1Char('_'));

    m_a2dpBusy = true;
    m_a2dpError.clear();
    Q_EMIT a2dpBusyChanged();
    Q_EMIT a2dpErrorChanged();

    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::finished, this, [this, proc, cleanMac, cleanProf](int exitCode, QProcess::ExitStatus) {
        const QString out = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
        m_a2dpBusy = false;
        if (exitCode != 0) {
            m_a2dpError = out.isEmpty() ? QStringLiteral("Failed to switch Bluetooth codec.") : out;
            Q_EMIT a2dpErrorChanged();
        } else {
            m_a2dpActiveCodec = cleanProf;
            Q_EMIT audioChanged();
        }
        Q_EMIT a2dpBusyChanged();
        QTimer::singleShot(600, this, [this, cleanMac]() {
            refreshA2dpCodecs(cleanMac);
        });
        proc->deleteLater();
    });
    proc->start(QStringLiteral("pactl"), {QStringLiteral("set-card-profile"), cardName, cleanProf});
}

void KcmY700Tools::setAuracast(bool enable, const QString &name, const QString &preset, const QString &code)
{
    if (!enable) {
        runAudioAction({QStringLiteral("stop")}, false);
        return;
    }
    const QString streamName = name.trimmed().isEmpty() ? QStringLiteral("Y700 Auracast") : name.trimmed();
    QStringList args{
        QStringLiteral("start"),
        QStringLiteral("--name"), streamName,
        QStringLiteral("--preset"), preset.isEmpty() ? QStringLiteral("48_2_1") : preset,
    };
    if (!code.trimmed().isEmpty()) {
        args << QStringLiteral("--code") << code.trimmed();
    }
    runAudioAction(args, false);
}

void KcmY700Tools::updateModelsList(const QString &dirPath, const QString &preferredModel)
{
    const QString cleanDir = expandTildePath(dirPath);
    m_llmModelsDir = cleanDir.isEmpty() ? (QDir::homePath() + QStringLiteral("/models")) : cleanDir;

    QVariantList models;
    const QDir modelsDir(m_llmModelsDir);
    if (modelsDir.exists()) {
        const QFileInfoList entries = modelsDir.entryInfoList(
            {QStringLiteral("*.gguf")}, QDir::Files, QDir::Name);
        for (const QFileInfo &info : entries) {
            const double sizeGiB = static_cast<double>(info.size()) / (1024.0 * 1024.0 * 1024.0);
            QVariantMap entry;
            entry.insert(QStringLiteral("path"), info.absoluteFilePath());
            entry.insert(QStringLiteral("label"),
                         QStringLiteral("%1 (%2 GiB)").arg(info.fileName(), QString::number(sizeGiB, 'f', 1)));
            models.append(entry);
        }
    }
    m_npuModels = models;

    QString selected = expandTildePath(preferredModel);
    if (!selected.isEmpty() && !QFileInfo::exists(selected)) {
        selected.clear();
    }
    if (selected.isEmpty() && !models.isEmpty()) {
        selected = models.first().toMap().value(QStringLiteral("path")).toString();
    }
    m_llmServerModel = selected;
}

void KcmY700Tools::scanModelsDir(const QString &dir)
{
    updateModelsList(dir, m_llmServerModel);
    Q_EMIT npuChanged();
}

void KcmY700Tools::refreshNpu()
{
    const QString cdspState = readSysfsText(
        QStringLiteral("/sys/class/remoteproc/remoteproc2/state"), QStringLiteral("unknown"));
    const bool cdspRunning = (cdspState == QLatin1String("running"));
    const bool devExists = QFileInfo::exists(QStringLiteral("/dev/fastrpc-cdsp"));

    QString envModelsDir = QDir::homePath() + QStringLiteral("/models");
    QString envModel;
    int envCtx = 4096;
    int envPort = 8080;
    bool envLazyLoad = false;
    int envIdleSec = 0;
    QString envReasoning = QStringLiteral("auto");
    QString envFlashAttn = QStringLiteral("on");
    QString envKvCache = QStringLiteral("f16");
    int envParallel = 1;
    bool envLan = false;
    bool envWebUi = true;
    bool envJinja = true;
    QString envHfToken;
    QString envExtraArgs;

    QFile envFile(llmEnvFilePath());
    if (envFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
        const QString content = QString::fromUtf8(envFile.readAll());
        for (const QString &rawLine : content.split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
            const QString line = rawLine.trimmed();
            if (line.startsWith(QLatin1Char('#'))) {
                continue;
            }
            const int eq = line.indexOf(QLatin1Char('='));
            if (eq <= 0) {
                continue;
            }
            const QString key = line.left(eq).trimmed();
            const QString val = unescapeSystemdEnvValue(line.mid(eq + 1));

            if (key == QLatin1String("Y700_LLM_MODELS_DIR")) {
                const QString expanded = expandTildePath(val);
                if (!expanded.isEmpty()) {
                    envModelsDir = expanded;
                }
            } else if (key == QLatin1String("Y700_LLM_MODEL")) {
                envModel = expandTildePath(val);
            } else if (key == QLatin1String("Y700_LLM_CTX")) {
                bool ok = false;
                const int parsed = val.toInt(&ok);
                if (ok && parsed >= 512 && parsed <= 131072) {
                    envCtx = parsed;
                }
            } else if (key == QLatin1String("Y700_LLM_PORT")) {
                bool ok = false;
                const int parsed = val.toInt(&ok);
                if (ok && parsed >= 1024 && parsed <= 65535) {
                    envPort = parsed;
                }
            } else if (key == QLatin1String("Y700_LLM_LAZY_LOAD")) {
                envLazyLoad = (val == QLatin1String("1") || val.toLower() == QLatin1String("true"));
            } else if (key == QLatin1String("Y700_LLM_IDLE_SEC")) {
                bool ok = false;
                const int parsed = val.toInt(&ok);
                if (ok && parsed >= 0 && parsed <= 86400) {
                    envIdleSec = parsed;
                }
            } else if (key == QLatin1String("Y700_LLM_REASONING")) {
                envReasoning = pickChoice(val, {QStringLiteral("auto"), QStringLiteral("on"), QStringLiteral("off")}, QStringLiteral("auto"));
            } else if (key == QLatin1String("Y700_LLM_FLASH_ATTN")) {
                envFlashAttn = pickChoice(val, {QStringLiteral("on"), QStringLiteral("auto"), QStringLiteral("off")}, QStringLiteral("on"));
            } else if (key == QLatin1String("Y700_LLM_KV_CACHE")) {
                envKvCache = pickChoice(val, {QStringLiteral("f16"), QStringLiteral("q8_0"), QStringLiteral("q4_0")}, QStringLiteral("f16"));
            } else if (key == QLatin1String("Y700_LLM_PARALLEL")) {
                bool ok = false;
                const int parsed = val.toInt(&ok);
                if (ok && parsed >= 1 && parsed <= 16) {
                    envParallel = parsed;
                }
            } else if (key == QLatin1String("Y700_LLM_LAN")) {
                envLan = (val == QLatin1String("1") || val.toLower() == QLatin1String("true"));
            } else if (key == QLatin1String("Y700_LLM_WEBUI")) {
                envWebUi = (val != QLatin1String("0") && val.toLower() != QLatin1String("false"));
            } else if (key == QLatin1String("Y700_LLM_JINJA")) {
                envJinja = (val != QLatin1String("0") && val.toLower() != QLatin1String("false"));
            } else if (key == QLatin1String("HF_TOKEN")) {
                envHfToken = val;
            } else if (key == QLatin1String("Y700_LLM_EXTRA_ARGS")) {
                envExtraArgs = val;
            }
        }
    }

    updateModelsList(envModelsDir, envModel);
    m_llmServerCtx = envCtx;
    m_llmServerPort = envPort;
    m_llmLazyLoad = envLazyLoad;
    m_llmIdleSeconds = envIdleSec;
    m_llmReasoning = envReasoning;
    m_llmFlashAttn = envFlashAttn;
    m_llmKvCache = envKvCache;
    m_llmParallel = envParallel;
    m_llmLanAccess = envLan;
    m_llmWebUi = envWebUi;
    m_llmJinja = envJinja;
    m_llmHfToken = envHfToken;
    m_llmExtraArgs = envExtraArgs;
    Q_EMIT npuChanged();

    auto *cdspProc = new QProcess(this);
    connect(cdspProc, &QProcess::finished, this, [this, cdspProc, cdspRunning, cdspState, devExists](int exitCode, QProcess::ExitStatus) {
        const QString daemonState = QString::fromUtf8(cdspProc->readAllStandardOutput()).trimmed();
        const bool cdsprpcdActive = (exitCode == 0 && daemonState == QLatin1String("active"));
        m_npuReady = cdspRunning && devExists && cdsprpcdActive;
        if (m_npuReady) {
            m_npuStatusText = QStringLiteral("Hexagon v81 (HTP0) · CDSP running · cdsprpcd active");
        } else {
            const QString devText = devExists ? QStringLiteral("dev present") : QStringLiteral("/dev/fastrpc-cdsp missing");
            const QString daemonText = cdsprpcdActive
                ? QStringLiteral("cdsprpcd active")
                : QStringLiteral("cdsprpcd %1").arg(daemonState.isEmpty() ? QStringLiteral("inactive") : daemonState);
            m_npuStatusText = QStringLiteral("Unavailable · CDSP %1 · %2 · %3")
                                  .arg(cdspState, devText, daemonText);
        }
        Q_EMIT npuChanged();
        cdspProc->deleteLater();
    });
    cdspProc->start(QStringLiteral("systemctl"), {QStringLiteral("is-active"), QStringLiteral("cdsprpcd.service")});

    auto *srvProc = new QProcess(this);
    connect(srvProc, &QProcess::finished, this, [this, srvProc](int exitCode, QProcess::ExitStatus) {
        const QString state = QString::fromUtf8(srvProc->readAllStandardOutput()).trimmed();
        m_llmServerOn = (exitCode == 0 && state == QLatin1String("active"));
        Q_EMIT npuChanged();
        srvProc->deleteLater();
    });
    srvProc->start(QStringLiteral("systemctl"),
                   {QStringLiteral("--user"), QStringLiteral("is-active"), QStringLiteral("y700-llm-server.service")});

    auto *bootProc = new QProcess(this);
    connect(bootProc, &QProcess::finished, this, [this, bootProc](int exitCode, QProcess::ExitStatus) {
        const QString state = QString::fromUtf8(bootProc->readAllStandardOutput()).trimmed();
        m_llmStartOnBoot = (exitCode == 0 && state == QLatin1String("enabled"));
        Q_EMIT npuChanged();
        bootProc->deleteLater();
    });
    bootProc->start(QStringLiteral("systemctl"),
                    {QStringLiteral("--user"), QStringLiteral("is-enabled"), QStringLiteral("y700-llm-server.service")});
}

bool KcmY700Tools::writeLlmEnvConfig(const QVariantMap &cfg, bool requireModelIfEager, int *outPort, QString *errOut)
{
    QString modelsDir = expandTildePath(cfg.value(QStringLiteral("modelsDir"), m_llmModelsDir).toString());
    if (modelsDir.isEmpty()) {
        modelsDir = QDir::homePath() + QStringLiteral("/models");
    }

    QString modelPath = expandTildePath(cfg.value(QStringLiteral("modelPath"), m_llmServerModel).toString());
    const bool lazyLoad = cfg.value(QStringLiteral("lazyLoad"), m_llmLazyLoad).toBool();

    const int rawIdle = cfg.value(QStringLiteral("idleSeconds"), m_llmIdleSeconds).toInt();
    const int idleSec = (rawIdle > 0 && rawIdle <= 86400) ? rawIdle : 0;

    const int rawCtx = cfg.value(QStringLiteral("ctx"), m_llmServerCtx).toInt();
    const int cleanCtx = (rawCtx >= 512 && rawCtx <= 131072) ? rawCtx : 4096;

    const int rawPort = cfg.value(QStringLiteral("port"), m_llmServerPort).toInt();
    const int cleanPort = (rawPort >= 1024 && rawPort <= 65535) ? rawPort : 8080;

    const QString reasoning = pickChoice(
        cfg.value(QStringLiteral("reasoning"), m_llmReasoning).toString(),
        {QStringLiteral("auto"), QStringLiteral("on"), QStringLiteral("off")},
        QStringLiteral("auto"));

    const QString flashAttn = pickChoice(
        cfg.value(QStringLiteral("flashAttn"), m_llmFlashAttn).toString(),
        {QStringLiteral("on"), QStringLiteral("auto"), QStringLiteral("off")},
        QStringLiteral("on"));

    const QString kvCache = pickChoice(
        cfg.value(QStringLiteral("kvCache"), m_llmKvCache).toString(),
        {QStringLiteral("f16"), QStringLiteral("q8_0"), QStringLiteral("q4_0")},
        QStringLiteral("f16"));

    const int rawParallel = cfg.value(QStringLiteral("parallel"), m_llmParallel).toInt();
    const int cleanParallel = (rawParallel >= 1 && rawParallel <= 16) ? rawParallel : 1;

    const bool lanAccess = cfg.value(QStringLiteral("lanAccess"), m_llmLanAccess).toBool();
    const bool webUi = cfg.value(QStringLiteral("webUi"), m_llmWebUi).toBool();
    const bool jinja = cfg.value(QStringLiteral("jinja"), m_llmJinja).toBool();

    QString hfToken = cfg.value(QStringLiteral("hfToken"), m_llmHfToken).toString().trimmed();
    hfToken.remove(QLatin1Char('\n'));
    hfToken.remove(QLatin1Char('\r'));

    QString extraArgs = cfg.value(QStringLiteral("extraArgs"), m_llmExtraArgs).toString().trimmed();
    extraArgs.remove(QLatin1Char('\n'));
    extraArgs.remove(QLatin1Char('\r'));

    if (requireModelIfEager && !lazyLoad && !hasModelOverrideFlag(extraArgs)) {
        if (modelPath.isEmpty() || !QFileInfo::exists(modelPath)) {
            if (errOut) {
                *errOut = QStringLiteral("No GGUF model selected or file is missing (enable On-Demand mode or pass -hf in Extra CLI Flags).");
            }
            return false;
        }
    }

    const QString envPath = llmEnvFilePath();
    QDir().mkpath(QFileInfo(envPath).absolutePath());
    QFile envFile(envPath);
    if (!envFile.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        if (errOut) {
            *errOut = QStringLiteral("Failed to write %1").arg(envPath);
        }
        return false;
    }
    envFile.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);

    QString payload;
    payload += QStringLiteral("Y700_LLM_MODELS_DIR=%1\n").arg(escapeSystemdEnvValue(modelsDir));
    if (!modelPath.isEmpty()) {
        payload += QStringLiteral("Y700_LLM_MODEL=%1\n").arg(escapeSystemdEnvValue(modelPath));
    }
    payload += QStringLiteral("Y700_LLM_LAZY_LOAD=%1\n").arg(lazyLoad ? 1 : 0);
    payload += QStringLiteral("Y700_LLM_IDLE_SEC=%1\n").arg(idleSec);
    payload += QStringLiteral("Y700_LLM_CTX=%1\n").arg(cleanCtx);
    payload += QStringLiteral("Y700_LLM_PORT=%1\n").arg(cleanPort);
    payload += QStringLiteral("Y700_LLM_REASONING=%1\n").arg(reasoning);
    payload += QStringLiteral("Y700_LLM_FLASH_ATTN=%1\n").arg(flashAttn);
    payload += QStringLiteral("Y700_LLM_KV_CACHE=%1\n").arg(kvCache);
    payload += QStringLiteral("Y700_LLM_PARALLEL=%1\n").arg(cleanParallel);
    payload += QStringLiteral("Y700_LLM_LAN=%1\n").arg(lanAccess ? 1 : 0);
    payload += QStringLiteral("Y700_LLM_WEBUI=%1\n").arg(webUi ? 1 : 0);
    payload += QStringLiteral("Y700_LLM_JINJA=%1\n").arg(jinja ? 1 : 0);
    if (!hfToken.isEmpty()) {
        payload += QStringLiteral("HF_TOKEN=%1\n").arg(escapeSystemdEnvValue(hfToken));
    }
    if (!extraArgs.isEmpty()) {
        payload += QStringLiteral("Y700_LLM_EXTRA_ARGS=%1\n").arg(escapeSystemdEnvValue(extraArgs));
    }

    envFile.write(payload.toUtf8());
    envFile.close();
    QFile::setPermissions(envPath, QFileDevice::ReadOwner | QFileDevice::WriteOwner);

    updateModelsList(modelsDir, modelPath);
    m_llmLazyLoad = lazyLoad;
    m_llmIdleSeconds = idleSec;
    m_llmServerCtx = cleanCtx;
    m_llmServerPort = cleanPort;
    m_llmReasoning = reasoning;
    m_llmFlashAttn = flashAttn;
    m_llmKvCache = kvCache;
    m_llmParallel = cleanParallel;
    m_llmLanAccess = lanAccess;
    m_llmWebUi = webUi;
    m_llmJinja = jinja;
    m_llmHfToken = hfToken;
    m_llmExtraArgs = extraArgs;

    if (outPort) {
        *outPort = cleanPort;
    }
    return true;
}

void KcmY700Tools::runSystemctlUserLlm(const QStringList &args, const QString &successText, const QString &failFallback)
{
    m_llmServerBusy = true;
    m_npuError.clear();
    Q_EMIT llmServerBusyChanged();
    Q_EMIT npuErrorChanged();

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc, successText, failFallback](int exitCode, QProcess::ExitStatus) {
        const QString out = QString::fromUtf8(proc->readAllStandardError() + proc->readAllStandardOutput()).trimmed();
        m_llmServerBusy = false;
        if (exitCode != 0) {
            m_npuError = out.isEmpty() ? failFallback : out;
        } else {
            m_npuError.clear();
            m_npuResultText = successText;
            Q_EMIT npuResultChanged();
        }
        Q_EMIT llmServerBusyChanged();
        Q_EMIT npuErrorChanged();
        refreshNpu();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("systemctl"), args);
}

void KcmY700Tools::saveLlmConfig(const QVariantMap &cfg)
{
    if (m_llmServerBusy) {
        return;
    }
    QString err;
    if (!writeLlmEnvConfig(cfg, false, nullptr, &err)) {
        m_npuError = err;
        Q_EMIT npuErrorChanged();
        return;
    }
    m_npuError.clear();
    m_npuResultText = QStringLiteral("Local AI Server settings saved.");
    Q_EMIT npuChanged();
    Q_EMIT npuErrorChanged();
    Q_EMIT npuResultChanged();
}

void KcmY700Tools::setLlmServer(bool enable, const QVariantMap &cfg)
{
    if (m_llmServerBusy) {
        return;
    }

    int port = m_llmServerPort;
    if (enable) {
        QString err;
        if (!writeLlmEnvConfig(cfg, true, &port, &err)) {
            m_npuError = err;
            Q_EMIT npuErrorChanged();
            return;
        }
    }

    const QString bindHost = cfg.value(QStringLiteral("lanAccess"), m_llmLanAccess).toBool()
        ? QStringLiteral("0.0.0.0")
        : QStringLiteral("127.0.0.1");

    runSystemctlUserLlm(
        {QStringLiteral("--user"), enable ? QStringLiteral("start") : QStringLiteral("stop"), QStringLiteral("y700-llm-server.service")},
        enable ? QStringLiteral("Local AI Server started on http://%1:%2").arg(bindHost).arg(port)
               : QStringLiteral("Local AI Server stopped."),
        QStringLiteral("Failed to %1 y700-llm-server.service.").arg(enable ? QStringLiteral("start") : QStringLiteral("stop")));
}

void KcmY700Tools::restartLlmServer(const QVariantMap &cfg)
{
    if (m_llmServerBusy) {
        return;
    }

    int port = m_llmServerPort;
    QString err;
    if (!writeLlmEnvConfig(cfg, true, &port, &err)) {
        m_npuError = err;
        Q_EMIT npuErrorChanged();
        return;
    }

    const QString bindHost = m_llmLanAccess ? QStringLiteral("0.0.0.0") : QStringLiteral("127.0.0.1");
    runSystemctlUserLlm(
        {QStringLiteral("--user"), QStringLiteral("restart"), QStringLiteral("y700-llm-server.service")},
        QStringLiteral("Local AI Server restarted on http://%1:%2").arg(bindHost).arg(port),
        QStringLiteral("Failed to restart y700-llm-server.service."));
}

void KcmY700Tools::setLlmStartOnBoot(bool enable, const QVariantMap &cfg)
{
    if (m_llmServerBusy) {
        return;
    }

    if (enable) {
        QString err;
        if (!writeLlmEnvConfig(cfg, false, nullptr, &err)) {
            m_npuError = err;
            Q_EMIT npuErrorChanged();
            return;
        }
    }

    runSystemctlUserLlm(
        {QStringLiteral("--user"), enable ? QStringLiteral("enable") : QStringLiteral("disable"), QStringLiteral("y700-llm-server.service")},
        enable ? QStringLiteral("Local AI Server enabled on boot.")
               : QStringLiteral("Local AI Server disabled on boot."),
        QStringLiteral("Failed to %1 y700-llm-server.service on boot.").arg(enable ? QStringLiteral("enable") : QStringLiteral("disable")));
}

void KcmY700Tools::runNpuCheck()
{
    if (m_npuActionBusy) {
        return;
    }

    m_npuActionBusy = true;
    m_npuActionLabel = QStringLiteral("Validating NPU (QNN HTP)…");
    m_npuError.clear();
    m_npuResultText.clear();
    Q_EMIT npuActionBusyChanged();
    Q_EMIT npuErrorChanged();
    Q_EMIT npuResultChanged();

    auto *proc = new QProcess(this);
    proc->setWorkingDirectory(QDir::homePath());
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        const QString out = QString::fromUtf8(proc->readAllStandardOutput() + proc->readAllStandardError());
        m_npuActionBusy = false;
        m_npuActionLabel.clear();

        if (exitCode != 0) {
            const QString trimmed = out.trimmed();
            m_npuError = trimmed.isEmpty() ? QStringLiteral("y700-npu-check failed.") : trimmed;
        } else {
            QString coreVer;
            QString unitTest;
            for (const QString &line : out.split(QLatin1Char('\n'))) {
                if (line.contains(QLatin1String("Core Version of the backend DSP:"))) {
                    coreVer = line.section(QLatin1Char(':'), 1).trimmed();
                } else if (line.contains(QLatin1String("Unit Test on the backend DSP:"))) {
                    unitTest = line.section(QLatin1Char(':'), 1).trimmed();
                    if (unitTest.endsWith(QLatin1Char('.'))) {
                        unitTest.chop(1);
                    }
                }
            }
            if (!coreVer.isEmpty() || !unitTest.isEmpty()) {
                m_npuResultText = QStringLiteral("%1 · QNN HTP Unit Test: %2")
                                      .arg(coreVer.isEmpty() ? QStringLiteral("Hexagon DSP") : coreVer,
                                           unitTest.isEmpty() ? QStringLiteral("Passed") : unitTest);
            } else {
                m_npuResultText = QStringLiteral("y700-npu-check passed.");
            }
            m_npuError.clear();
        }

        Q_EMIT npuActionBusyChanged();
        Q_EMIT npuResultChanged();
        Q_EMIT npuErrorChanged();
        refreshNpu();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("/usr/local/bin/y700-npu-check"), {});
}

void KcmY700Tools::runNpuBench(const QString &modelPath)
{
    if (m_npuActionBusy || m_llmServerOn) {
        return;
    }

    m_npuActionBusy = true;
    m_npuActionLabel = QStringLiteral("Running HTP0 benchmark (pp128 / tg64)…");
    m_npuError.clear();
    m_npuResultText.clear();
    Q_EMIT npuActionBusyChanged();
    Q_EMIT npuErrorChanged();
    Q_EMIT npuResultChanged();

    auto *proc = new QProcess(this);
    proc->setWorkingDirectory(QDir::homePath());
    if (!modelPath.trimmed().isEmpty()) {
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.insert(QStringLiteral("Y700_LLM_MODEL"), expandTildePath(modelPath));
        proc->setProcessEnvironment(env);
    }
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        const QString out = QString::fromUtf8(proc->readAllStandardOutput() + proc->readAllStandardError());
        m_npuActionBusy = false;
        m_npuActionLabel.clear();

        if (exitCode != 0) {
            const QString trimmed = out.trimmed();
            m_npuError = trimmed.isEmpty() ? QStringLiteral("y700-llm bench failed.") : trimmed;
        } else {
            QString ppRate;
            QString tgRate;
            for (const QString &line : out.split(QLatin1Char('\n'))) {
                if (!line.startsWith(QLatin1Char('|'))) {
                    continue;
                }
                const QStringList cols = line.split(QLatin1Char('|'), Qt::SkipEmptyParts);
                if (cols.size() < 2) {
                    continue;
                }
                const QString testCol = cols.at(cols.size() - 2).trimmed();
                const QString tpsCol = cols.last().trimmed();
                if (testCol == QLatin1String("pp128")) {
                    ppRate = tpsCol;
                } else if (testCol == QLatin1String("tg64")) {
                    tgRate = tpsCol;
                }
            }
            if (!ppRate.isEmpty() || !tgRate.isEmpty()) {
                m_npuResultText = QStringLiteral("HTP0 Benchmark · pp128: %1 t/s · tg64: %2 t/s")
                                      .arg(ppRate.isEmpty() ? QStringLiteral("?") : ppRate,
                                           tgRate.isEmpty() ? QStringLiteral("?") : tgRate);
            } else {
                m_npuResultText = QStringLiteral("HTP0 Benchmark completed.");
            }
            m_npuError.clear();
        }

        Q_EMIT npuActionBusyChanged();
        Q_EMIT npuResultChanged();
        Q_EMIT npuErrorChanged();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("/usr/local/bin/y700-llm"), {QStringLiteral("bench")});
}

void KcmY700Tools::buildLlamaCpp()
{
    if (m_npuActionBusy || m_llmServerBusy) {
        return;
    }
    m_npuActionBusy = true;
    m_npuActionLabel = QStringLiteral("Cloning & compiling llama.cpp (may take several minutes)…");
    m_npuError.clear();
    m_npuResultText.clear();
    Q_EMIT npuActionBusyChanged();
    Q_EMIT npuErrorChanged();
    Q_EMIT npuResultChanged();

    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        const QString out = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
        m_npuActionBusy = false;
        m_npuActionLabel.clear();
        if (exitCode != 0) {
            const QStringList lines = out.split(QLatin1Char('\n'));
            m_npuError = lines.isEmpty() ? QStringLiteral("llama.cpp build failed.")
                                         : lines.mid(qMax(0, lines.size() - 6)).join(QLatin1Char('\n'));
        } else {
            m_npuResultText = QStringLiteral("llama.cpp compiled & installed to /opt/llama-hexagon.");
            m_npuError.clear();
        }
        Q_EMIT npuActionBusyChanged();
        Q_EMIT npuErrorChanged();
        Q_EMIT npuResultChanged();
        refreshNpu();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("/usr/local/bin/y700-llm-setup"), {QStringLiteral("build-llama")});
}

void KcmY700Tools::downloadGemma4(const QString &modelsDir)
{
    if (m_npuActionBusy) {
        return;
    }
    const QString targetDir = expandTildePath(modelsDir.isEmpty() ? m_llmModelsDir : modelsDir);
    m_npuActionBusy = true;
    m_npuActionLabel = QStringLiteral("Downloading Gemma 4 E2B Q4_0 (~3.1 GiB)…");
    m_npuError.clear();
    m_npuResultText.clear();
    Q_EMIT npuActionBusyChanged();
    Q_EMIT npuErrorChanged();
    Q_EMIT npuResultChanged();

    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    if (!m_llmHfToken.isEmpty()) {
        env.insert(QStringLiteral("HF_TOKEN"), m_llmHfToken);
    }
    proc->setProcessEnvironment(env);
    connect(proc, &QProcess::finished, this, [this, proc, targetDir](int exitCode, QProcess::ExitStatus) {
        const QString out = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
        m_npuActionBusy = false;
        m_npuActionLabel.clear();
        if (exitCode != 0) {
            const QStringList lines = out.split(QLatin1Char('\n'));
            m_npuError = lines.isEmpty() ? QStringLiteral("Model download failed.")
                                         : lines.mid(qMax(0, lines.size() - 4)).join(QLatin1Char('\n'));
        } else {
            m_npuResultText = QStringLiteral("Downloaded gemma-4-E2B_q4_0-it.gguf to %1").arg(targetDir);
            m_npuError.clear();
        }
        Q_EMIT npuActionBusyChanged();
        Q_EMIT npuErrorChanged();
        Q_EMIT npuResultChanged();
        scanModelsDir(targetDir);
        proc->deleteLater();
    });
    proc->start(QStringLiteral("/usr/local/bin/y700-llm-setup"),
                {QStringLiteral("download-gemma4"), targetDir});
}

QString KcmY700Tools::dspPresetsDir() const
{
    const QString dataHome = qEnvironmentVariable(
        "XDG_DATA_HOME",
        QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation));
    return dataHome + QStringLiteral("/y700-dsp/presets");
}

void KcmY700Tools::openDspPresetsDir()
{
    const QString dir = dspPresetsDir();
    QDir().mkpath(dir);
    QProcess::startDetached(QStringLiteral("xdg-open"), {dir});
}

void KcmY700Tools::refreshDsp()
{
    QProcess statusProc;
    statusProc.start(QStringLiteral("/usr/local/bin/y700-sound-mode"), {QStringLiteral("status")});
    if (statusProc.waitForFinished(3000) && statusProc.exitCode() == 0) {
        const QString out = QString::fromUtf8(statusProc.readAllStandardOutput());
        QStringList presets;
        QString active = QStringLiteral("Off");
        for (const QString &line : out.split(QLatin1Char('\n'))) {
            if (line.startsWith(QLatin1String("active="))) {
                active = line.mid(7).trimmed();
                if (active.isEmpty()) {
                    active = QStringLiteral("Off");
                }
            } else if (line.startsWith(QLatin1String("preset="))) {
                const QString p = line.mid(7).trimmed();
                if (!p.isEmpty()) {
                    presets.append(p);
                }
            }
        }
        if (!presets.isEmpty()) {
            m_dspPresets = presets;
        }
        m_dspActivePreset = active;
    }

    QProcess dumpProc;
    dumpProc.start(QStringLiteral("/usr/local/bin/y700-sound-mode"), {QStringLiteral("dump")});
    if (dumpProc.waitForFinished(3000) && dumpProc.exitCode() == 0) {
        const QJsonDocument doc = QJsonDocument::fromJson(dumpProc.readAllStandardOutput());
        if (doc.isObject()) {
            m_dspConfig = doc.object().toVariantMap();
        }
    }

    Q_EMIT dspChanged();
}

void KcmY700Tools::setDspPreset(const QString &preset)
{
    if (m_dspBusy) {
        return;
    }
    m_dspBusy = true;
    m_dspError.clear();
    Q_EMIT dspBusyChanged();
    Q_EMIT dspErrorChanged();

    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        const QString out = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
        m_dspBusy = false;
        if (exitCode != 0) {
            m_dspError = out.isEmpty() ? QStringLiteral("Failed to apply sound preset.") : out;
            Q_EMIT dspErrorChanged();
        }
        Q_EMIT dspBusyChanged();
        refreshDsp();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("/usr/local/bin/y700-sound-mode"), {QStringLiteral("set"), preset});
}

void KcmY700Tools::applyDspConfig(const QVariantMap &cfg)
{
    const QByteArray payload = QJsonDocument(QJsonObject::fromVariantMap(cfg)).toJson(QJsonDocument::Compact);
    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::finished, this, [this, proc, cfg](int exitCode, QProcess::ExitStatus) {
        const QString out = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
        if (exitCode != 0) {
            m_dspError = out.isEmpty() ? QStringLiteral("Failed to apply DSP settings.") : out;
            Q_EMIT dspErrorChanged();
        } else {
            m_dspError.clear();
            m_dspConfig = cfg;
            m_dspActivePreset = QStringLiteral("Custom");
            Q_EMIT dspErrorChanged();
            Q_EMIT dspChanged();
        }
        proc->deleteLater();
    });
    proc->start(QStringLiteral("/usr/local/bin/y700-sound-mode"),
                {QStringLiteral("apply-json"), QString::fromUtf8(payload)});
}

void KcmY700Tools::saveDspPreset(const QString &name, const QVariantMap &cfg)
{
    const QString clean = name.trimmed();
    if (clean.isEmpty()) {
        m_dspError = QStringLiteral("Enter a preset name first.");
        Q_EMIT dspErrorChanged();
        return;
    }
    const QByteArray payload = QJsonDocument(QJsonObject::fromVariantMap(cfg)).toJson(QJsonDocument::Compact);
    m_dspBusy = true;
    m_dspError.clear();
    Q_EMIT dspBusyChanged();
    Q_EMIT dspErrorChanged();

    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        const QString out = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
        m_dspBusy = false;
        if (exitCode != 0) {
            m_dspError = out.isEmpty() ? QStringLiteral("Failed to save preset.") : out;
            Q_EMIT dspErrorChanged();
        }
        Q_EMIT dspBusyChanged();
        refreshDsp();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("/usr/local/bin/y700-sound-mode"),
                {QStringLiteral("save"), clean, QString::fromUtf8(payload)});
}

void KcmY700Tools::deleteDspPreset(const QString &name)
{
    const QString clean = name.trimmed();
    if (clean.isEmpty() || clean == QLatin1String("Off") || clean == QLatin1String("Custom")) {
        return;
    }
    m_dspBusy = true;
    m_dspError.clear();
    Q_EMIT dspBusyChanged();
    Q_EMIT dspErrorChanged();

    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        const QString out = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
        m_dspBusy = false;
        if (exitCode != 0) {
            m_dspError = out.isEmpty() ? QStringLiteral("Failed to delete preset.") : out;
            Q_EMIT dspErrorChanged();
        }
        Q_EMIT dspBusyChanged();
        refreshDsp();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("/usr/local/bin/y700-sound-mode"), {QStringLiteral("delete"), clean});
}

// --- Plug-In Automation & Auto Charge Bypass ---

void KcmY700Tools::refreshPlugConfig()
{
    QVariantMap cfg;
    cfg.insert(QStringLiteral("enabled"), false);
    cfg.insert(QStringLiteral("auto_bypass"), false);
    cfg.insert(QStringLiteral("auto_bypass_min_pct"), 80);
    cfg.insert(QStringLiteral("auto_bypass_min_mv"), 0);
    cfg.insert(QStringLiteral("caffeine"), false);
    cfg.insert(QStringLiteral("refresh_rate"), QString());
    cfg.insert(QStringLiteral("perf_mode"), QString());
    cfg.insert(QStringLiteral("sound_mode"), QString());
    cfg.insert(QStringLiteral("on_plug_cmd"), QString());
    cfg.insert(QStringLiteral("on_unplug_cmd"), QString());

    QFile file(plugConfigFilePath());
    if (file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        const QJsonDocument doc = QJsonDocument::fromJson(file.readAll());
        if (doc.isObject()) {
            const QVariantMap parsed = doc.object().toVariantMap();
            for (auto it = parsed.constBegin(); it != parsed.constEnd(); ++it) {
                cfg.insert(it.key(), it.value());
            }
        }
    }
    m_plugConfig = cfg;
    Q_EMIT plugConfigChanged();
}

void KcmY700Tools::savePlugConfig(const QVariantMap &cfg)
{
    const QString path = plugConfigFilePath();
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile file(path);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        m_plugError = QStringLiteral("Cannot write %1").arg(path);
        Q_EMIT plugErrorChanged();
        return;
    }
    file.write(QJsonDocument(QJsonObject::fromVariantMap(cfg)).toJson(QJsonDocument::Indented));
    file.close();

    m_plugConfig = cfg;
    m_plugError.clear();
    Q_EMIT plugConfigChanged();
    Q_EMIT plugErrorChanged();

    const bool enabled = cfg.value(QStringLiteral("enabled")).toBool();
    QProcess::startDetached(QStringLiteral("systemctl"),
                            {QStringLiteral("--user"),
                             enabled ? QStringLiteral("enable") : QStringLiteral("disable"),
                             QStringLiteral("--now"),
                             QStringLiteral("y700-plug-watch.service")});
}

// --- Performance & Thermals ---

void KcmY700Tools::refreshPerf()
{
    QProcess perfProc;
    perfProc.start(QStringLiteral("/usr/local/bin/y700-perf-mode"), {QStringLiteral("get")});
    if (perfProc.waitForFinished(2000) && perfProc.exitCode() == 0) {
        const QString p = QString::fromUtf8(perfProc.readAllStandardOutput()).trimmed();
        if (!p.isEmpty()) {
            m_perfMode = p;
        }
    }

    // Hottest SoC thermal zone + battery temp
    double maxSocC = 0.0;
    QDir tzDir(QStringLiteral("/sys/class/thermal"));
    for (const QString &name : tzDir.entryList({QStringLiteral("thermal_zone*")}, QDir::Dirs)) {
        const QString base = tzDir.absoluteFilePath(name);
        const QString type = readSysfsText(base + QStringLiteral("/type"));
        if (type.startsWith(QLatin1String("cpu-")) || type.startsWith(QLatin1String("gpuss-")) ||
            type.startsWith(QLatin1String("nspss-"))) {
            const double c = readSysfsInt(base + QStringLiteral("/temp"), 0) / 1000.0;
            if (c > maxSocC && c < 150.0) {
                maxSocC = c;
            }
        }
    }
    const double battC = readSysfsInt(QStringLiteral("/sys/class/power_supply/qcom-battmgr-bat/temp"), 0) / 10.0;
    m_thermalText = QStringLiteral("SoC max %1 °C · Battery %2 °C")
                        .arg(QString::number(maxSocC, 'f', 1), QString::number(battC, 'f', 1));

    const QString gpuLine = readSysfsText(QStringLiteral("/run/y700-gpu.txt"));
    m_gpuText = gpuLine.isEmpty() ? QStringLiteral("Unavailable") : gpuLine;

    const QString zramStat = readSysfsText(QStringLiteral("/sys/block/zram0/mm_stat"));
    const QStringList cols = zramStat.split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);
    qint64 diskBytes = readSysfsText(QStringLiteral("/sys/block/zram0/disksize")).toLongLong();
    int configuredMib = -1;
    {
        QProcess memProc;
        memProc.start(QStringLiteral("/usr/bin/tb323fu-ctl"), {QStringLiteral("--json"), QStringLiteral("memory")});
        if (memProc.waitForFinished(1500) && memProc.exitCode() == 0) {
            const QJsonObject rootObj = QJsonDocument::fromJson(memProc.readAllStandardOutput()).object();
            const QJsonObject memObj = rootObj.value(QStringLiteral("Memory")).toObject();
            if (memObj.contains(QStringLiteral("ZramSizeMib"))) {
                configuredMib = memObj.value(QStringLiteral("ZramSizeMib")).toInt(-1);
            }
            if (diskBytes <= 0 && memObj.contains(QStringLiteral("ZramDiskSize"))) {
                diskBytes = static_cast<qint64>(memObj.value(QStringLiteral("ZramDiskSize")).toDouble(0));
            }
        }
    }
    if (configuredMib == 0) {
        m_zramSize = QStringLiteral("ram");
    } else if (configuredMib > 0) {
        const int gb = qMax(1, static_cast<int>(qRound(configuredMib / 1024.0)));
        m_zramSize = QStringLiteral("%1G").arg(gb);
    } else if (diskBytes > 0) {
        const int gb = qMax(1, static_cast<int>(qRound(diskBytes / (1024.0 * 1024.0 * 1024.0))));
        m_zramSize = QStringLiteral("%1G").arg(gb);
    }
    if (cols.size() >= 2 && diskBytes > 0) {
        const double diskGiB = diskBytes / (1024.0 * 1024.0 * 1024.0);
        const double origMiB = cols.at(0).toDouble() / (1024.0 * 1024.0);
        const double compMiB = cols.at(1).toDouble() / (1024.0 * 1024.0);
        const double ratio = (compMiB > 0.1) ? (origMiB / compMiB) : 0.0;
        m_zramText = QStringLiteral("%1 GiB total · %2 MiB in %3 MiB RAM (%4× zstd)")
                         .arg(QString::number(diskGiB, 'f', 1),
                              QString::number(origMiB, 'f', 0),
                              QString::number(compMiB, 'f', 0),
                              QString::number(ratio, 'f', 1));
    } else {
        m_zramText = QStringLiteral("Inactive");
    }

    Q_EMIT perfChanged();
}

static void startPrivilegedSystemctl(QProcess *proc, const QStringList &args)
{
    QStringList shArgs = {
        QStringLiteral("-c"),
        QStringLiteral("systemctl --no-ask-password \"$@\" 2>/dev/null || exec pkexec systemctl \"$@\""),
        QStringLiteral("_")
    };
    shArgs.append(args);
    proc->start(QStringLiteral("/bin/sh"), shArgs);
}

void KcmY700Tools::setZramSize(const QString &size)
{
    const QString clean = size.trimmed();
    QString ctlArg;
    if (clean == QLatin1String("ram")) {
        ctlArg = QStringLiteral("ram");
    } else {
        static const QStringList allowed = {
            QStringLiteral("2G"), QStringLiteral("4G"), QStringLiteral("6G"),
            QStringLiteral("8G"), QStringLiteral("10G"), QStringLiteral("12G"),
            QStringLiteral("16G")
        };
        if (!allowed.contains(clean)) {
            return;
        }
        bool ok = false;
        const int gb = clean.left(clean.size() - 1).toInt(&ok);
        if (!ok || gb < 1) {
            return;
        }
        ctlArg = QString::number(gb * 1024);
    }

    m_zramSize = clean;
    Q_EMIT perfChanged();

    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int, QProcess::ExitStatus) {
        refreshPerf();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("/usr/bin/tb323fu-ctl"),
                {QStringLiteral("memory"), QStringLiteral("zram"), QStringLiteral("size"), ctlArg});
}

void KcmY700Tools::setPerfMode(const QString &mode)
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int, QProcess::ExitStatus) {
        refreshPerf();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("/usr/local/bin/y700-perf-mode"), {QStringLiteral("set"), mode});
}

// --- Display & Sensors ---

void KcmY700Tools::refreshDisplaySensors()
{
    QProcess hzProc;
    hzProc.start(QStringLiteral("/usr/local/bin/y700-refresh-rate"), {QStringLiteral("get")});
    if (hzProc.waitForFinished(2000) && hzProc.exitCode() == 0) {
        bool ok = false;
        const int hz = QString::fromUtf8(hzProc.readAllStandardOutput()).trimmed().toInt(&ok);
        if (ok && hz > 0) {
            m_refreshRate = hz;
        }
    }

    auto isUnitActive = [](const QString &unit, bool user) -> bool {
        QProcess p;
        QStringList args;
        if (user) {
            args << QStringLiteral("--user");
        }
        args << QStringLiteral("is-active") << QStringLiteral("--quiet") << unit;
        p.start(QStringLiteral("systemctl"), args);
        return p.waitForFinished(1500) && p.exitCode() == 0;
    };

    m_autoBrightnessOn = isUnitActive(QStringLiteral("y700-autobrightness.service"), true);
    m_oskAutoHideOn = isUnitActive(QStringLiteral("y700-osk-auto.service"), true);
    m_hallLidOn = isUnitActive(QStringLiteral("y700-hall-lid.service"), false);
    bool nativeLid = false;
    if (!m_hallLidOn) {
        QDir inpDir(QStringLiteral("/sys/class/input"));
        for (const QString &entry : inpDir.entryList({QStringLiteral("input*")}, QDir::Dirs)) {
            const QString swHex = readSysfsText(inpDir.filePath(entry + QStringLiteral("/capabilities/sw")));
            bool ok = false;
            const qulonglong swVal = swHex.toULongLong(&ok, 16);
            if (ok && (swVal & 1ULL)) {
                nativeLid = true;
                m_hallLidOn = true;
                break;
            }
        }
    }
    m_gyroServerOn = isUnitActive(QStringLiteral("y700-gyro.service"), false);
    m_speakerRotateOn = isUnitActive(QStringLiteral("y700-speaker-rotate.service"), true);

    QProcess oskProc;
    oskProc.start(QStringLiteral("/usr/local/bin/y700-osk-auto"), {QStringLiteral("status")});
    if (oskProc.waitForFinished(1500) && oskProc.exitCode() == 0) {
        const QString out = QString::fromUtf8(oskProc.readAllStandardOutput());
        for (const QString &line : out.split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
            if (line.startsWith(QLatin1String("keyboards="))) {
                m_oskKeyboardText = line.mid(10).trimmed();
            }
        }
    }

    QProcess luxProc;
    luxProc.start(QStringLiteral("busctl"),
                  {QStringLiteral("get-property"),
                   QStringLiteral("net.hadess.SensorProxy"),
                   QStringLiteral("/net/hadess/SensorProxy"),
                   QStringLiteral("net.hadess.SensorProxy"),
                   QStringLiteral("LightLevel")});
    if (luxProc.waitForFinished(1500) && luxProc.exitCode() == 0) {
        const QString out = QString::fromUtf8(luxProc.readAllStandardOutput()).trimmed();
        const QStringList parts = out.split(QLatin1Char(' '), Qt::SkipEmptyParts);
        if (parts.size() >= 2) {
            m_luxText = QStringLiteral("%1 lux").arg(QString::number(parts.at(1).toDouble(), 'f', 1));
        }
    }

    QProcess oriProc;
    oriProc.start(QStringLiteral("busctl"),
                  {QStringLiteral("get-property"),
                   QStringLiteral("net.hadess.SensorProxy"),
                   QStringLiteral("/net/hadess/SensorProxy"),
                   QStringLiteral("net.hadess.SensorProxy"),
                   QStringLiteral("AccelerometerOrientation")});
    if (oriProc.waitForFinished(1500) && oriProc.exitCode() == 0) {
        QString out = QString::fromUtf8(oriProc.readAllStandardOutput()).trimmed();
        if (out.startsWith(QLatin1String("s \"")) && out.endsWith(QLatin1Char('"'))) {
            out = out.mid(3, out.size() - 4);
        }
        m_orientationText = out;
    }

    m_hallLidState = nativeLid
                         ? QStringLiteral("Active (native kernel SW_LID via systemd-logind)")
                         : (m_hallLidOn ? QStringLiteral("Active (y700-hall-lid.service)")
                                        : QStringLiteral("Disabled"));

    // Speaker L/R channel map from PipeWire
    QProcess spkProc;
    spkProc.start(QStringLiteral("/usr/local/bin/y700-speaker-rotate"), {QStringLiteral("--status")});
    if (spkProc.waitForFinished(1500) && spkProc.exitCode() == 0) {
        const QString out = QString::fromUtf8(spkProc.readAllStandardOutput()).trimmed();
        if (!out.isEmpty()) {
            m_speakerMapText = out;
        }
    }

    m_doubleTapWakeOn = (readSysfsText(QStringLiteral("/sys/bus/spi/devices/spi0.0/power/wakeup"))
                         == QLatin1String("enabled"));

    Q_EMIT displayChanged();
    Q_EMIT sensorsChanged();
    Q_EMIT audioChanged();
}

void KcmY700Tools::setRefreshRate(int hz)
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int, QProcess::ExitStatus) {
        refreshDisplaySensors();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("/usr/local/bin/y700-refresh-rate"), {QStringLiteral("set"), QString::number(hz)});
}

void KcmY700Tools::setDoubleTapWake(bool enable)
{
    m_doubleTapWakeOn = enable;
    Q_EMIT displayChanged();
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int, QProcess::ExitStatus) {
        refreshDisplaySensors();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("systemctl"),
                {enable ? QStringLiteral("start") : QStringLiteral("stop"),
                 QStringLiteral("y700-double-tap-wake.service")});
}

void KcmY700Tools::setAutoBrightness(bool enable)
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int, QProcess::ExitStatus) {
        refreshDisplaySensors();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("systemctl"),
                {QStringLiteral("--user"),
                 enable ? QStringLiteral("enable") : QStringLiteral("disable"),
                 QStringLiteral("--now"),
                 QStringLiteral("y700-autobrightness.service")});
}

void KcmY700Tools::setOskAutoHide(bool enable)
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int, QProcess::ExitStatus) {
        refreshDisplaySensors();
        refreshServices();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("systemctl"),
                {QStringLiteral("--user"),
                 enable ? QStringLiteral("enable") : QStringLiteral("disable"),
                 QStringLiteral("--now"),
                 QStringLiteral("y700-osk-auto.service")});
}

void KcmY700Tools::setHallLid(bool enable)
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int, QProcess::ExitStatus) {
        refreshDisplaySensors();
        proc->deleteLater();
    });
    startPrivilegedSystemctl(proc,
                             {enable ? QStringLiteral("start") : QStringLiteral("stop"),
                              QStringLiteral("y700-hall-lid.service")});
}

void KcmY700Tools::setGyroServer(bool enable)
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int, QProcess::ExitStatus) {
        refreshDisplaySensors();
        proc->deleteLater();
    });
    startPrivilegedSystemctl(proc,
                             {enable ? QStringLiteral("start") : QStringLiteral("stop"),
                              QStringLiteral("y700-gyro.service")});
}

void KcmY700Tools::setBtAutoReconnect(bool enable)
{
    const QString dirPath = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation)
                            + QStringLiteral("/y700");
    QDir().mkpath(dirPath);
    const QString flagPath = dirPath + QStringLiteral("/bt-audio-no-resume");
    if (enable) {
        QFile::remove(flagPath);
    } else {
        QFile f(flagPath);
        if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            f.write("1\n");
        }
    }
    m_btAutoReconnectOn = enable;
    Q_EMIT audioChanged();
}

void KcmY700Tools::clearSensorStatus()
{
    if (!m_sensorStatusText.isEmpty()) {
        m_sensorStatusText.clear();
        Q_EMIT sensorsChanged();
    }
}

void KcmY700Tools::clearHardwareStatus()
{
    if (!m_hardwareStatusText.isEmpty()) {
        m_hardwareStatusText.clear();
        Q_EMIT hardwareChanged();
    }
}

void KcmY700Tools::restartSensorStack()
{
    if (m_sensorActionBusy) {
        return;
    }
    m_sensorActionBusy = true;
    m_sensorStatusText = QStringLiteral("Restarting ADSP sensors & iio-sensor-proxy…");
    Q_EMIT sensorActionBusyChanged();
    Q_EMIT sensorsChanged();

    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        m_sensorActionBusy = false;
        m_sensorStatusText = (exitCode == 0)
            ? QStringLiteral("Sensor stack restarted cleanly.")
            : QStringLiteral("Restart failed: %1").arg(QString::fromUtf8(proc->readAllStandardOutput()).trimmed());
        Q_EMIT sensorActionBusyChanged();
        refreshDisplaySensors();
        proc->deleteLater();
    });
    startPrivilegedSystemctl(proc,
                             {QStringLiteral("restart"),
                              QStringLiteral("hexagonrpcd.service"),
                              QStringLiteral("iio-sensor-proxy.service")});
}

void KcmY700Tools::setSpeakerRotate(bool enable)
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int, QProcess::ExitStatus) {
        refreshDisplaySensors();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("systemctl"),
                {QStringLiteral("--user"),
                 enable ? QStringLiteral("enable") : QStringLiteral("disable"),
                 QStringLiteral("--now"),
                 QStringLiteral("y700-speaker-rotate.service")});
}

// --- Hardware: Flashlight, Haptics, USB-C, Remoteprocs, System ---

void KcmY700Tools::refreshHardware()
{
    m_flashBrightness = readSysfsInt(QStringLiteral("/sys/class/leds/white:flash/brightness"), 0);
    const QString stateDir = qEnvironmentVariable(
        "XDG_STATE_HOME", QDir::homePath() + QStringLiteral("/.local/state"));
    const int saved = readSysfsInt(stateDir + QStringLiteral("/y700-flash-brightness"), 128);
    m_flashSavedBrightness = qBound(1, saved, m_flashMaxBrightness);

    QProcess fbProc;
    fbProc.start(QStringLiteral("gsettings"),
                 {QStringLiteral("get"), QStringLiteral("org.sigxcpu.feedbackd"), QStringLiteral("profile")});
    if (fbProc.waitForFinished(1500) && fbProc.exitCode() == 0) {
        QString prof = QString::fromUtf8(fbProc.readAllStandardOutput()).trimmed();
        prof.remove(QLatin1Char('\''));
        if (!prof.isEmpty()) {
            m_hapticProfile = prof;
        }
    }

    QProcess hapProc;
    hapProc.start(QStringLiteral("tb323fu-ctl"), {QStringLiteral("--json"), QStringLiteral("haptics")});
    if (hapProc.waitForFinished(1500) && hapProc.exitCode() == 0) {
        const QJsonDocument doc = QJsonDocument::fromJson(hapProc.readAllStandardOutput());
        const QJsonObject hap = doc.object().value(QStringLiteral("Haptics")).toObject();
        if (!hap.isEmpty()) {
            m_hapticStrength = qBound(0, hap.value(QStringLiteral("Strength")).toInt(100), 100);
            QStringList motors;
            for (const QJsonValue &v : hap.value(QStringLiteral("Motors")).toArray()) {
                const QString m = v.toString();
                if (!m.isEmpty()) {
                    motors.append(m.at(0).toUpper() + m.mid(1));
                }
            }
            const bool fbPresent = !QStandardPaths::findExecutable(QStringLiteral("feedbackd")).isEmpty();
            m_hapticMotorsText = QStringLiteral("Dual 170 Hz LRA (%1 AW86937) · feedbackd %2")
                                     .arg(motors.isEmpty() ? QStringLiteral("2×") : motors.join(QStringLiteral(" + ")),
                                          fbPresent ? QStringLiteral("ready") : QStringLiteral("not installed"));
        }
    }

    const QString dataRole = readSysfsText(QStringLiteral("/sys/class/typec/port0/data_role"), QStringLiteral("unknown"));
    const QString pwrRole = readSysfsText(QStringLiteral("/sys/class/typec/port0/power_role"), QStringLiteral("unknown"));
    m_usbcRoleText = QStringLiteral("Data: %1 · Power: %2").arg(dataRole, pwrRole);

    const QString dpStat = readSysfsText(QStringLiteral("/sys/class/drm/card1-DP-1/status"), QStringLiteral("unknown"));
    m_dpStatusText = dpStat;

    QStringList rprocs;
    for (int i = 0; i < 4; ++i) {
        const QString base = QStringLiteral("/sys/class/remoteproc/remoteproc%1").arg(i);
        const QString name = readSysfsText(base + QStringLiteral("/name"));
        const QString st = readSysfsText(base + QStringLiteral("/state"));
        if (!name.isEmpty()) {
            rprocs.append(QStringLiteral("%1: %2").arg(name.toUpper(), st));
        }
    }
    m_remoteprocText = rprocs.isEmpty() ? QStringLiteral("Unavailable") : rprocs.join(QStringLiteral(" · "));

    QProcess bootProc;
    bootProc.start(QStringLiteral("systemctl"), {QStringLiteral("is-active"), QStringLiteral("tb323fu-kernel-confirm.service")});
    const bool bootOk = bootProc.waitForFinished(1000);
    Q_UNUSED(bootOk);
    const QString bootState = QString::fromUtf8(bootProc.readAllStandardOutput()).trimmed();
    m_systemInfoText = QStringLiteral("Linux %1 · Slot B (%2)")
                           .arg(QSysInfo::kernelVersion(),
                                bootState.isEmpty() ? QStringLiteral("active") : bootState);

    QProcess sdProc;
    sdProc.start(QStringLiteral("/usr/local/bin/y700-sd-retimer"), {QStringLiteral("status")});
    if (sdProc.waitForFinished(1500) && sdProc.exitCode() == 0) {
        QMap<QString, QString> kv;
        const QString out = QString::fromUtf8(sdProc.readAllStandardOutput());
        for (const QString &line : out.split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
            const int eq = line.indexOf(QLatin1Char('='));
            if (eq > 0) {
                kv.insert(line.left(eq).trimmed(), line.mid(eq + 1).trimmed());
            }
        }
        m_sdRetimerOn = (kv.value(QStringLiteral("calibrate")) == QLatin1String("1"));
        const QString card = kv.value(QStringLiteral("card"), QStringLiteral("none"));
        const int mhz = kv.value(QStringLiteral("clock_mhz"), QStringLiteral("0")).toInt();
        const bool mounted = (kv.value(QStringLiteral("mounted")) == QLatin1String("1"));
        if (card == QLatin1String("none")) {
            m_sdRetimerText = m_sdRetimerOn
                ? QStringLiteral("No card inserted · 202 MHz calibration armed")
                : QStringLiteral("No card inserted · 100 MHz default");
        } else {
            const QString clkStr = mhz > 0 ? QStringLiteral("%1 MHz").arg(mhz)
                                           : (m_sdRetimerOn ? QStringLiteral("202 MHz armed") : QStringLiteral("100 MHz"));
            m_sdRetimerText = QStringLiteral("%1 · %2 · %3")
                                  .arg(card, clkStr, mounted ? QStringLiteral("Mounted") : QStringLiteral("Unmounted"));
        }
    }

    Q_EMIT hardwareChanged();
}

void KcmY700Tools::setFlashBrightness(int val)
{
    const int clamped = qBound(0, val, m_flashMaxBrightness);
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc, clamped](int exitCode, QProcess::ExitStatus) {
        if (exitCode == 0) {
            m_flashBrightness = clamped;
            if (clamped > 0) {
                m_flashSavedBrightness = clamped;
            }
            m_hardwareStatusText.clear();
        } else {
            m_hardwareStatusText = QStringLiteral("Failed to set flashlight brightness.");
        }
        Q_EMIT hardwareChanged();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("/usr/local/bin/y700-flashlight"),
                {QStringLiteral("set"), QString::number(clamped)});
}

void KcmY700Tools::toggleFlash(bool enable)
{
    setFlashBrightness(enable ? m_flashSavedBrightness : 0);
}

void KcmY700Tools::setHapticProfile(const QString &profile)
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int, QProcess::ExitStatus) {
        refreshHardware();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("gsettings"),
                {QStringLiteral("set"), QStringLiteral("org.sigxcpu.feedbackd"), QStringLiteral("profile"), profile});
}

void KcmY700Tools::setHapticStrength(int pct)
{
    const int clamped = qBound(0, pct, 100);
    m_hapticStrength = clamped;
    Q_EMIT hardwareChanged();
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [proc](int, QProcess::ExitStatus) {
        proc->deleteLater();
    });
    proc->start(QStringLiteral("tb323fu-ctl"),
                {QStringLiteral("haptics"), QStringLiteral("strength"), QString::number(clamped)});
}

void KcmY700Tools::testHapticMotor(const QString &which)
{
    const QString target = pickChoice(
        which,
        {QStringLiteral("left"), QStringLiteral("right"), QStringLiteral("both")},
        QStringLiteral("both"));
    QProcess::startDetached(QStringLiteral("tb323fu-ctl"),
                            {QStringLiteral("haptics"), QStringLiteral("test"), target});
}

void KcmY700Tools::testFeedbackEvent(const QString &eventName)
{
    if (m_hapticProfile == QLatin1String("silent")) {
        m_hardwareStatusText = QStringLiteral("Haptic profile is Silent — feedbackd event muted.");
        Q_EMIT hardwareChanged();
        return;
    }
    const QString ev = pickChoice(
        eventName,
        {QStringLiteral("key-pressed"), QStringLiteral("button-pressed"), QStringLiteral("notification-new-generic"), QStringLiteral("theme-demo")},
        QStringLiteral("notification-new-generic"));
    QProcess::startDetached(QStringLiteral("fbcli"),
                            {QStringLiteral("-E"), ev, QStringLiteral("-t"), QStringLiteral("1")});
}

void KcmY700Tools::testRumble()
{
    if (m_hapticProfile == QLatin1String("silent")) {
        m_hardwareStatusText = QStringLiteral("Haptic profile is Silent — vibration skipped.");
        Q_EMIT hardwareChanged();
        return;
    }
    m_hardwareStatusText.clear();
    Q_EMIT hardwareChanged();
    if (m_hapticProfile == QLatin1String("quiet")) {
        QProcess::startDetached(QStringLiteral("/usr/local/bin/y700-rumble"),
                                {QStringLiteral("22000"), QStringLiteral("180")});
    } else {
        QProcess::startDetached(QStringLiteral("/usr/local/bin/y700-rumble"),
                                {QStringLiteral("65535"), QStringLiteral("450")});
    }
}

void KcmY700Tools::retrainUsbC()
{
    m_hardwareStatusText = QStringLiteral("Retraining USB-C SuperSpeed link…");
    Q_EMIT hardwareChanged();
    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        m_hardwareStatusText = (exitCode == 0)
            ? QStringLiteral("USB-C retrain completed.")
            : QStringLiteral("USB-C retrain failed: %1").arg(QString::fromUtf8(proc->readAllStandardOutput()).trimmed());
        refreshHardware();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("systemctl"), {QStringLiteral("start"), QStringLiteral("y700-usb-ss-retrain.service")});
}

void KcmY700Tools::setSdRetimer(bool enable)
{
    m_hardwareStatusText = enable
        ? QStringLiteral("Calibrating microSD BH201 retimer for 202 MHz…")
        : QStringLiteral("Switching microSD back to 100 MHz default…");
    Q_EMIT hardwareChanged();
    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::finished, this, [this, proc, enable](int exitCode, QProcess::ExitStatus) {
        if (exitCode == 0) {
            m_hardwareStatusText = enable
                ? QStringLiteral("microSD 202 MHz retimer enabled (takes effect immediately when unmounted, or on next reinsert/boot).")
                : QStringLiteral("microSD 202 MHz retimer disabled (100 MHz default).");
        } else {
            m_hardwareStatusText = QStringLiteral("microSD retimer switch failed: %1")
                                       .arg(QString::fromUtf8(proc->readAllStandardOutput()).trimmed());
        }
        refreshHardware();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("systemctl"),
                {enable ? QStringLiteral("start") : QStringLiteral("stop"),
                 QStringLiteral("y700-sd-retimer.service")});
}

// --- Hardware: AW22127 RGB LED Ring ---

void KcmY700Tools::runLedRingCmd(const QStringList &args)
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        const QByteArray out = proc->readAllStandardOutput().trimmed();
        if (exitCode == 0 && out.startsWith('{')) {
            const QJsonDocument doc = QJsonDocument::fromJson(out);
            if (doc.isObject()) {
                m_ledRingState = doc.object().toVariantMap();
                Q_EMIT ledRingChanged();
            }
        }
        proc->deleteLater();
    });
    proc->start(QStringLiteral("/usr/local/bin/y700-ledring"), args);
}

void KcmY700Tools::refreshLedRing()
{
    runLedRingCmd({QStringLiteral("status"), QStringLiteral("--json")});
}

void KcmY700Tools::setLedRingPreset(const QString &preset)
{
    runLedRingCmd({QStringLiteral("set-preset"), preset});
}

void KcmY700Tools::setLedRingColor(const QString &color)
{
    runLedRingCmd({QStringLiteral("set-color"), color});
}

void KcmY700Tools::setLedRingBrightness(int val)
{
    runLedRingCmd({QStringLiteral("set-brightness"), QString::number(qBound(10, val, 255))});
}

void KcmY700Tools::setLedRingSpeed(int ms)
{
    runLedRingCmd({QStringLiteral("set-speed"), QString::number(qBound(1000, ms, 20000))});
}

void KcmY700Tools::setLedRingRule(const QString &rule, bool enable)
{
    runLedRingCmd({QStringLiteral("set-rule"), rule, enable ? QStringLiteral("on") : QStringLiteral("off")});
}

void KcmY700Tools::setLedRingRulePreset(const QString &rule, const QString &preset)
{
    runLedRingCmd({QStringLiteral("set-rule-preset"), rule, preset});
}

void KcmY700Tools::pulseLedRing(const QString &color, int count)
{
    const QString useColor = color.trimmed().isEmpty() ? QStringLiteral("#3c78ff") : color.trimmed();
    m_ledRingStatusText = QStringLiteral("Sending test pulse (%1)…").arg(useColor);
    Q_EMIT ledRingChanged();
    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::finished, this, [this, proc, useColor](int exitCode, QProcess::ExitStatus) {
        if (exitCode == 0) {
            m_ledRingStatusText = QStringLiteral("Test pulse sent (%1).").arg(useColor);
        } else {
            m_ledRingStatusText = QStringLiteral("Pulse failed: %1")
                                      .arg(QString::fromUtf8(proc->readAllStandardOutput()).trimmed());
        }
        Q_EMIT ledRingChanged();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("/usr/local/bin/y700-ledring"),
                {QStringLiteral("pulse"), useColor, QString::number(qBound(1, count, 10))});
}

void KcmY700Tools::clearLedRingStatus()
{
    if (!m_ledRingStatusText.isEmpty()) {
        m_ledRingStatusText.clear();
        Q_EMIT ledRingChanged();
    }
}

// --- Services: Droidloom + Managed Services ---

void KcmY700Tools::refreshServices()
{
    auto checkUnit = [](const QString &unit, bool isUser) -> QString {
        QProcess p;
        QStringList args;
        if (isUser) {
            args << QStringLiteral("--user");
        }
        args << QStringLiteral("is-active") << unit;
        p.start(QStringLiteral("systemctl"), args);
        if (p.waitForFinished(1500)) {
            return QString::fromUtf8(p.readAllStandardOutput()).trimmed();
        }
        return QStringLiteral("unknown");
    };

    const QString dlState = checkUnit(QStringLiteral("droidloom.service"), true);
    const QString dldState = checkUnit(QStringLiteral("droidloomd.service"), false);
    m_droidloomOn = (dlState == QLatin1String("active"));

    {
        QProcess pe;
        pe.start(QStringLiteral("systemctl"),
                 {QStringLiteral("--user"), QStringLiteral("is-enabled"), QStringLiteral("droidloom.service")});
        m_droidloomStartOnBoot = pe.waitForFinished(1500) && pe.exitCode() == 0;
    }

    int idleMin = 30;
    QString idleExtra;
    {
        QProcess pi;
        pi.start(QStringLiteral("/usr/local/bin/y700-droidloom-idle"), {QStringLiteral("status")});
        if (pi.waitForFinished(1500) && pi.exitCode() == 0) {
            int remMin = 0;
            for (const QString &line : QString::fromUtf8(pi.readAllStandardOutput()).split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
                const int eq = line.indexOf(QLatin1Char('='));
                if (eq <= 0) continue;
                const QString k = line.left(eq).trimmed();
                const QString v = line.mid(eq + 1).trimmed();
                if (k == QLatin1String("timeout_min")) idleMin = v.toInt();
                else if (k == QLatin1String("remaining_min")) remMin = v.toInt();
            }
            if (idleMin > 0) {
                idleExtra = m_droidloomOn
                    ? QStringLiteral(" · Auto-stop: %1 min (%2 min left)").arg(idleMin).arg(remMin)
                    : QStringLiteral(" · Auto-stop: %1 min").arg(idleMin);
            } else {
                idleExtra = QStringLiteral(" · Auto-stop: Off");
            }
        }
    }
    m_droidloomIdleMin = idleMin;

    const bool proxyReady = QFile::exists(QStringLiteral("/usr/local/bin/waydroid")) &&
                            QFile::exists(QStringLiteral("/var/lib/waydroid/waydroid.cfg"));
    m_droidloomStatusText = QStringLiteral("Session: %1 · Daemon: %2 · Waydroid Tile Proxy: %3%4")
                                .arg(dlState, dldState, proxyReady ? QStringLiteral("Active") : QStringLiteral("Missing"), idleExtra);

    const auto hasModOrFs = [](const QString &name) -> bool {
        if (QFile::exists(QStringLiteral("/sys/module/") + name)) {
            return true;
        }
        const QString fs = readSysfsText(QStringLiteral("/proc/filesystems"));
        if (fs.contains(name)) {
            return true;
        }
        QProcess p;
        p.start(QStringLiteral("modinfo"), {QStringLiteral("-n"), name});
        return p.waitForFinished(1000) && p.exitCode() == 0;
    };
    const bool hasBinder = readSysfsText(QStringLiteral("/proc/filesystems")).contains(QLatin1String("binder"));
    const bool hasPsi = QFile::exists(QStringLiteral("/proc/pressure/memory"));
    const bool hasUserNs = readSysfsInt(QStringLiteral("/proc/sys/user/max_user_namespaces"), 0) > 0;
    const bool hasOverlay = hasModOrFs(QStringLiteral("overlay"));
    const bool hasVeth = hasModOrFs(QStringLiteral("veth"));
    const bool hasNft = hasModOrFs(QStringLiteral("nf_tables"));
    const bool kernelOk = hasBinder && hasPsi && hasUserNs && hasOverlay && hasVeth && hasNft;

    const auto mark = [](bool ok) -> QString { return ok ? QStringLiteral("✓") : QStringLiteral("✗"); };
    const bool repoEnabled = QFile::exists(QStringLiteral("/etc/pacman.d/droidloom.conf"));
    const bool dlInstalled = QFile::exists(QStringLiteral("/usr/bin/droidloomctl"));
    m_droidloomInstallText = QStringLiteral("Kernel: %1 (binder %2 · PSI %3 · user_ns %4 · overlay %5 · veth %6 · nf_tables %7)\n"
                                            "Repo: %8 · Packages: %9")
                                 .arg(kernelOk ? QStringLiteral("Ready") : QStringLiteral("Missing modules"),
                                      mark(hasBinder), mark(hasPsi), mark(hasUserNs),
                                      mark(hasOverlay), mark(hasVeth), mark(hasNft),
                                      repoEnabled ? QStringLiteral("Enabled") : QStringLiteral("Not configured"),
                                      dlInstalled ? QStringLiteral("Installed") : QStringLiteral("Not installed"));

    struct SvcDef {
        const char *title;
        const char *desc;
        const char *unit;
        bool isUser;
    };
    const SvcDef defs[] = {
        {"Hexagon NPU (llama-server)", "Local Gemma 4 AI server on HTP0", "y700-llm-server.service", true},
        {"Droidloom Android Runtime", "Android apps & Waydroid Quick Tile backend", "droidloom.service", true},
        {"Plug-In Automation Watcher", "Auto Charge Bypass & plug-in rules", "y700-plug-watch.service", true},
        {"ALS Auto-Brightness", "Ambient light screen dimming", "y700-autobrightness.service", true},
        {"Auto-Hide On-Screen Keyboard", "Disable OSK when USB/BT keyboard is connected", "y700-osk-auto.service", true},
        {"Speaker Auto-Rotation", "Swap L/R channels on screen rotate", "y700-speaker-rotate.service", true},
        {"6-Axis DSU Gyro Server", "Motion server on 127.0.0.1:26760", "y700-gyro.service", false},
        {"Smart Cover Hall Lid", "Magnetic cover sleep switch", "y700-hall-lid.service", false},
    };

    QVariantList list;
    for (const auto &d : defs) {
        const QString st = checkUnit(QString::fromLatin1(d.unit), d.isUser);
        QVariantMap m;
        m.insert(QStringLiteral("title"), QString::fromLatin1(d.title));
        m.insert(QStringLiteral("desc"), QString::fromLatin1(d.desc));
        m.insert(QStringLiteral("unit"), QString::fromLatin1(d.unit));
        m.insert(QStringLiteral("isUser"), d.isUser);
        m.insert(QStringLiteral("active"), st == QLatin1String("active"));
        m.insert(QStringLiteral("state"), st);
        list.append(m);
    }
    m_managedServices = list;
    Q_EMIT servicesChanged();
}

void KcmY700Tools::setDroidloom(bool enable)
{
    if (m_droidloomBusy) {
        return;
    }
    m_droidloomBusy = true;
    m_servicesError.clear();
    Q_EMIT servicesBusyChanged();
    Q_EMIT servicesErrorChanged();

    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        m_droidloomBusy = false;
        if (exitCode != 0) {
            m_servicesError = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
            Q_EMIT servicesErrorChanged();
        }
        Q_EMIT servicesBusyChanged();
        refreshServices();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("systemctl"),
                {QStringLiteral("--user"),
                 enable ? QStringLiteral("start") : QStringLiteral("stop"),
                 QStringLiteral("droidloom.service")});
}

void KcmY700Tools::setDroidloomStartOnBoot(bool enable)
{
    m_servicesError.clear();
    QProcess p;
    p.start(QStringLiteral("systemctl"),
            {QStringLiteral("--user"),
             enable ? QStringLiteral("enable") : QStringLiteral("disable"),
             QStringLiteral("droidloom.service")});
    if (!p.waitForFinished(3000) || p.exitCode() != 0) {
        m_servicesError = QString::fromUtf8(p.readAllStandardError()).trimmed();
        Q_EMIT servicesErrorChanged();
    }
    refreshServices();
}

void KcmY700Tools::setDroidloomIdleMin(int minutes)
{
    m_servicesError.clear();
    QProcess p;
    p.start(QStringLiteral("/usr/local/bin/y700-droidloom-idle"),
            {QStringLiteral("set"), QString::number(minutes)});
    if (!p.waitForFinished(3000) || p.exitCode() != 0) {
        m_servicesError = QString::fromUtf8(p.readAllStandardError()).trimmed();
        Q_EMIT servicesErrorChanged();
    }
    refreshServices();
}

// --- Privacy Center (y700-privacy-kill + y700-privacy-watch) ---

void KcmY700Tools::refreshPrivacy()
{
    m_privacyError.clear();

    {
        QProcess p;
        p.start(QStringLiteral("/usr/local/bin/y700-privacy-kill"), {QStringLiteral("status")});
        if (p.waitForFinished(2000) && p.exitCode() == 0) {
            for (const QString &line : QString::fromUtf8(p.readAllStandardOutput()).split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
                const int eq = line.indexOf(QLatin1Char('='));
                if (eq <= 0) continue;
                const QString k = line.left(eq).trimmed();
                const QString v = line.mid(eq + 1).trimmed();
                if (k == QLatin1String("mic")) m_privacyMicAllowed = (v != QLatin1String("blocked"));
                else if (k == QLatin1String("camera")) m_privacyCamAllowed = (v != QLatin1String("blocked"));
                else if (k == QLatin1String("location")) m_privacyLocAllowed = (v != QLatin1String("blocked"));
            }
        }
    }

    QVariantList activeList;
    {
        const QString runDir = qEnvironmentVariable("XDG_RUNTIME_DIR", QStringLiteral("/tmp"));
        QFile f(runDir + QStringLiteral("/y700-privacy-active.json"));
        if (f.open(QIODevice::ReadOnly)) {
            const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
            if (doc.isObject()) {
                activeList = doc.object().value(QStringLiteral("active")).toArray().toVariantList();
            }
        }
    }
    m_privacyActive = activeList;

    QVariantList histList;
    {
        const QString stateHome = qEnvironmentVariable(
            "XDG_STATE_HOME", QDir::homePath() + QStringLiteral("/.local/state"));
        QFile f(stateHome + QStringLiteral("/y700/privacy.jsonl"));
        if (f.open(QIODevice::ReadOnly | QIODevice::Text)) {
            const QStringList lines = QString::fromUtf8(f.readAll()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
            for (int i = lines.size() - 1; i >= 0 && histList.size() < 30; --i) {
                const QJsonDocument doc = QJsonDocument::fromJson(lines.at(i).toUtf8());
                if (doc.isObject()) {
                    histList.append(doc.object().toVariantMap());
                }
            }
        }
    }
    m_privacyHistory = histList;

    Q_EMIT privacyChanged();
}

void KcmY700Tools::setPrivacySensor(const QString &sensor, bool allow)
{
    if (m_privacyBusy) {
        return;
    }
    m_privacyBusy = true;
    m_privacyError.clear();
    Q_EMIT privacyChanged();

    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        m_privacyBusy = false;
        if (exitCode != 0) {
            m_privacyError = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
        }
        proc->deleteLater();
        refreshPrivacy();
    });
    proc->start(QStringLiteral("/usr/local/bin/y700-privacy-kill"),
                {QStringLiteral("set"), sensor, allow ? QStringLiteral("allow") : QStringLiteral("block")});
}

void KcmY700Tools::clearPrivacyHistory()
{
    const QString stateHome = qEnvironmentVariable(
        "XDG_STATE_HOME", QDir::homePath() + QStringLiteral("/.local/state"));
    QFile::remove(stateHome + QStringLiteral("/y700/privacy.jsonl"));
    refreshPrivacy();
}

void KcmY700Tools::restartDroidloom()
{
    if (m_droidloomBusy) {
        return;
    }
    m_droidloomBusy = true;
    m_servicesError.clear();
    Q_EMIT servicesBusyChanged();
    Q_EMIT servicesErrorChanged();

    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        m_droidloomBusy = false;
        if (exitCode != 0) {
            m_servicesError = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
            Q_EMIT servicesErrorChanged();
        }
        Q_EMIT servicesBusyChanged();
        refreshServices();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("systemctl"),
                {QStringLiteral("--user"), QStringLiteral("restart"), QStringLiteral("droidloom.service")});
}

void KcmY700Tools::toggleManagedService(const QString &unit, bool isUser, bool enable)
{
    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        if (exitCode != 0) {
            m_servicesError = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
            Q_EMIT servicesErrorChanged();
        }
        refreshServices();
        refreshDisplaySensors();
        refreshNpu();
        proc->deleteLater();
    });
    if (isUser) {
        proc->start(QStringLiteral("systemctl"),
                    {QStringLiteral("--user"),
                     enable ? QStringLiteral("start") : QStringLiteral("stop"),
                     unit});
    } else {
        startPrivilegedSystemctl(proc,
                                 {enable ? QStringLiteral("start") : QStringLiteral("stop"),
                                  unit});
    }
}

void KcmY700Tools::copyToClipboard(const QString &text)
{
    if (QClipboard *cb = QGuiApplication::clipboard()) {
        cb->setText(text);
    }
}

void KcmY700Tools::copyDroidloomInstallCmd()
{
    const QString cmd = QStringLiteral(
        "sudo tee /etc/pacman.d/droidloom.conf <<'EOF'\n"
        "[droidloom]\n"
        "SigLevel = Never\n"
        "Server = https://denialwm.github.io/droidloom/aarch64\n"
        "CacheServer = https://github.com/denialwm/droidloom/releases/download/packages\n"
        "EOF\n"
        "grep -q 'droidloom.conf' /etc/pacman.conf || echo 'Include = /etc/pacman.d/droidloom.conf' | sudo tee -a /etc/pacman.conf\n"
        "sudo pacman -Sy droidloom-runtime droidloom-base droidloom-image droidloom-gapps\n"
        "systemctl --user enable --now droidloom.service\n");
    copyToClipboard(cmd);
}

void KcmY700Tools::refreshCompat()
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        if (exitCode == 0) {
            QVariantMap map;
            const QString out = QString::fromUtf8(proc->readAllStandardOutput());
            for (const QString &line : out.split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
                const int eq = line.indexOf(QLatin1Char('='));
                if (eq > 0) {
                    map.insert(line.left(eq).trimmed(), line.mid(eq + 1).trimmed());
                }
            }
            m_compatStatus = map;
            Q_EMIT compatChanged();
        }
        proc->deleteLater();
    });
    proc->start(QStringLiteral("/usr/local/bin/y700-compat-setup"), {QStringLiteral("status")});
}

void KcmY700Tools::runCompatAction(const QString &action, const QString &label)
{
    if (m_compatBusy) {
        return;
    }
    m_compatBusy = true;
    m_compatActionLabel = label;
    m_compatError.clear();
    m_compatResultText.clear();
    Q_EMIT compatBusyChanged();
    Q_EMIT compatErrorChanged();
    Q_EMIT compatResultChanged();

    auto *proc = new QProcess(this);
    proc->setProcessChannelMode(QProcess::MergedChannels);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        const QString out = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
        const QStringList lines = out.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        const QString tail = lines.isEmpty() ? QString() : lines.mid(qMax(0, lines.size() - 3)).join(QLatin1Char('\n'));
        m_compatBusy = false;
        m_compatActionLabel.clear();
        if (exitCode != 0) {
            m_compatError = tail.isEmpty() ? QStringLiteral("Action failed.") : tail;
        } else {
            m_compatResultText = tail.isEmpty() ? QStringLiteral("Completed.") : tail;
        }
        Q_EMIT compatBusyChanged();
        Q_EMIT compatErrorChanged();
        Q_EMIT compatResultChanged();
        refreshCompat();
        proc->deleteLater();
    });
    proc->start(QStringLiteral("/usr/local/bin/y700-compat-setup"), {action});
}

K_PLUGIN_CLASS_WITH_JSON(KcmY700Tools, "kcm_y700tools.json")

#include "kcm_y700tools.moc"
