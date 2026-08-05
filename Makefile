APP       := CPUTemp.app
APPDIR    ?= /Applications
LABEL     := local.CPUTemp
AGENT     := $(HOME)/Library/LaunchAgents/$(LABEL).plist
INSTALLED := $(APPDIR)/$(APP)

.PHONY: build run install uninstall autostart autostart-off dump clean

## build          — собрать CPUTemp.app в текущей папке
build:
	./build.sh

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
	@mkdir -p "$(HOME)/Library/LaunchAgents"
	sed 's|@BINARY@|$(INSTALLED)/Contents/MacOS/CPUTemp|' packaging/LaunchAgent.plist.in > "$(AGENT)"
	@launchctl unload "$(AGENT)" 2>/dev/null || true
	launchctl load "$(AGENT)"
	@echo "Автозапуск включён: $(AGENT)"

## autostart-off  — отключить автозапуск, приложение оставить
autostart-off:
	@launchctl unload "$(AGENT)" 2>/dev/null || true
	@rm -f "$(AGENT)"
	@echo "Автозапуск выключен"

## uninstall      — убрать автозапуск и удалить приложение
uninstall: autostart-off
	@pkill -x CPUTemp 2>/dev/null || true
	rm -rf "$(INSTALLED)"
	@echo "Удалено: $(INSTALLED)"

## dump           — распечатать все найденные датчики
dump: build
	./$(APP)/Contents/MacOS/CPUTemp --dump

## clean          — удалить собранный бандл из папки проекта
clean:
	rm -rf "$(APP)"
