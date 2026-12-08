// SPDX-License-Identifier: MIT
#include "counters.hpp"
#include "reader.hpp"
#include <KPluginFactory>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QVariant>
#include <systemstats/SensorContainer.h>
#include <systemstats/SensorObject.h>
#include <systemstats/SensorPlugin.h>
#include <systemstats/SensorProperty.h>
#include <limits>
#include <vector>

namespace {
constexpr double unavailable = std::numeric_limits<double>::quiet_NaN();

struct Device {
    QString path;
    bool hasEngineNs = false;
    KSysGuard::SensorProperty *usage = nullptr;
    KSysGuard::SensorProperty *frequency = nullptr;
    KSysGuard::SensorProperty *temperature = nullptr;
    y700::Activity rate;
};

QJsonObject readSysmonJson() {
    QFile file(QStringLiteral("/run/y700-sysmon.json"));
    if (!file.open(QIODevice::ReadOnly)) return {};
    return QJsonDocument::fromJson(file.readAll()).object();
}
}

class AdrenoPlugin final : public KSysGuard::SensorPlugin {
    Q_OBJECT
    std::vector<Device> devices_;
    QElapsedTimer clock_;

public:
    AdrenoPlugin(QObject *parent, const QVariantList &args) : SensorPlugin(parent, args) {
        clock_.start();
        auto *group = new KSysGuard::SensorContainer(QStringLiteral("adreno"), QStringLiteral("Adreno GPU"), this);
        QDir directory(QStringLiteral("/sys/class/devfreq"));
        for (const auto &entry : directory.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name)) {
            const auto path = directory.filePath(entry);
            if (QFileInfo(QFileInfo(path + QStringLiteral("/device/driver")).canonicalFilePath()).fileName() != QStringLiteral("adreno")) {
                continue;
            }
            const bool hasEngine = QFileInfo::exists(path + QStringLiteral("/gpu_engine_ns"));
            auto *object = new KSysGuard::SensorObject(QStringLiteral("gpu%1").arg(devices_.size()), QStringLiteral("Adreno 840 GPU"), group);

            auto *usage = new KSysGuard::SensorProperty(QStringLiteral("usage"), QStringLiteral("GPU activity"), unavailable, object);
            usage->setUnit(KSysGuard::UnitPercent);
            usage->setMin(0);
            usage->setMax(100);
            usage->setDescription(QStringLiteral("GPU execution utilization across all clients (gpu_engine_ns or DRM fdinfo via y700-gpu-sample)."));

            auto *frequency = new KSysGuard::SensorProperty(QStringLiteral("coreFrequency"), QStringLiteral("GPU frequency"), unavailable, object);
            frequency->setUnit(KSysGuard::UnitMegaHertz);
            frequency->setDescription(QStringLiteral("Driver-reported Adreno devfreq clock frequency."));

            auto *temperature = new KSysGuard::SensorProperty(QStringLiteral("temperature"), QStringLiteral("GPU temperature"), unavailable, object);
            temperature->setUnit(KSysGuard::UnitCelsius);
            temperature->setDescription(QStringLiteral("Peak gpuss thermal zone temperature."));

            devices_.push_back({path, hasEngine, usage, frequency, temperature, {}});
        }
    }

    QString providerName() const override { return QStringLiteral("y700-adreno"); }

    void update() override {
        QJsonObject sysmon;
        bool loadedSysmon = false;
        auto getSysmon = [&]() -> const QJsonObject & {
            if (!loadedSysmon) {
                sysmon = readSysmonJson();
                loadedSysmon = true;
            }
            return sysmon;
        };

        for (auto &device : devices_) {
            if (device.usage->isSubscribed()) {
                if (device.hasEngineNs) {
                    auto counter = y700::read_counter(device.path + QStringLiteral("/gpu_engine_ns"));
                    if (counter) {
                        auto value = device.rate.sample(*counter, clock_.nsecsElapsed());
                        device.usage->setValue(value.value_or(unavailable));
                    } else {
                        device.rate.reset();
                        device.usage->setValue(unavailable);
                    }
                } else {
                    const auto &obj = getSysmon();
                    if (obj.contains(QStringLiteral("gpu_pct"))) {
                        device.usage->setValue(std::clamp(obj.value(QStringLiteral("gpu_pct")).toDouble(), 0.0, 100.0));
                    } else {
                        device.usage->setValue(unavailable);
                    }
                }
            } else {
                device.rate.reset();
            }

            if (device.frequency->isSubscribed()) {
                auto value = y700::read_counter(device.path + QStringLiteral("/cur_freq"));
                if (value) {
                    device.frequency->setValue(double(*value) / 1000000.0);
                } else {
                    const auto &obj = getSysmon();
                    device.frequency->setValue(obj.contains(QStringLiteral("gpu_mhz")) ? obj.value(QStringLiteral("gpu_mhz")).toDouble() : unavailable);
                }
            }

            if (device.temperature->isSubscribed()) {
                const auto &obj = getSysmon();
                if (obj.contains(QStringLiteral("gpu_temp")) && obj.value(QStringLiteral("gpu_temp")).toDouble() > 0.0) {
                    device.temperature->setValue(obj.value(QStringLiteral("gpu_temp")).toDouble());
                } else {
                    device.temperature->setValue(unavailable);
                }
            }
        }
    }
};

K_PLUGIN_CLASS_WITH_JSON(AdrenoPlugin, "plugin.json")
#include "plugin.moc"
