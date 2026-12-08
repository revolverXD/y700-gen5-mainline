CC ?= cc
CFLAGS ?= -O3 -Wall -Wextra -fPIC
LDFLAGS ?= -shared -lm

TARGET = y700_dsp.so
PREFIX ?= /usr
LADSPA_DIR ?= $(PREFIX)/lib/ladspa

all: $(TARGET)

$(TARGET): y700_dsp.c ladspa_abi.h
	$(CC) $(CFLAGS) -o $@ y700_dsp.c $(LDFLAGS)

install: $(TARGET)
	install -Dm755 $(TARGET) "$(DESTDIR)$(LADSPA_DIR)/$(TARGET)"

clean:
	rm -f $(TARGET)

.PHONY: all install clean
