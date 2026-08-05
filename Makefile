APP       := CPUTemp.app
APPDIR    ?= /Applications
# Пусто по умолчанию: build.sh сам возьмёт версию из ближайшего git-тега.
VERSION   ?=
INSTALLED := $(APPDIR)/$(APP)
BINARY    := $(INSTALLED)/Contents/MacOS/CPUTemp

.PHONY: build run install uninstall autostart autostart-off dmg icon dump clean

## build          — собрать CPUTemp.app в текущей папке
build:
	VERSION="$(VERSION)" ./build.sh

## run            — собрать и запустить, не устанавливая
run: build
	@pkill -x CPUTemp 2>/dev/null || true
	open ./$(APP)

## install        — собрать, положить в $(APPDIR) и запустить
install: build
	@pkill -x CPUTemp 2>/dev/null || true
	rm -rf "$(INSTALLED)"
	cp -R "$(APP)" "$(APPDIR)/"
	open "$(INSTALLED)"
	@echo "Установлено: $(INSTALLED)"

## autostart      — установить и запускать при входе в систему
autostart: install
	@sleep 1
	"$(BINARY)" --login-item on

## autostart-off  — отключить автозапуск, приложение оставить
autostart-off:
	@"$(BINARY)" --login-item off 2>/dev/null || echo "Приложение не установлено в $(APPDIR)"

## uninstall      — убрать автозапуск и удалить приложение
uninstall:
	@"$(BINARY)" --login-item off 2>/dev/null || true
	@pkill -x CPUTemp 2>/dev/null || true
	rm -rf "$(INSTALLED)"
	@echo "Удалено: $(INSTALLED)"

## dmg            — собрать образ для раздачи людям
dmg:
	VERSION="$(VERSION)" packaging/make-dmg.sh

## icon           — пересобрать packaging/AppIcon.icns
icon:
	swift packaging/MakeIcon.swift packaging/AppIcon.icns

## dump           — распечатать все найденные датчики
dump: build
	./$(APP)/Contents/MacOS/CPUTemp --dump

## clean          — удалить собранное из папки проекта
clean:
	rm -rf "$(APP)" CPUTemp-*.dmg
