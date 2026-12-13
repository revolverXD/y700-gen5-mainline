CC ?= gcc
CFLAGS ?= -O2 -Wall -Wextra
PKG_CFLAGS := $(shell pkg-config --cflags glib-2.0 gio-2.0 gobject-2.0) -I/usr/include/libssc
PKG_LIBS   := $(shell pkg-config --libs glib-2.0 gio-2.0 gobject-2.0) -lssc -lm

all: y700-gyro

y700-gyro: y700-gyro.c
	$(CC) $(CFLAGS) $(PKG_CFLAGS) -o $@ $< $(PKG_LIBS)

install: y700-gyro
	install -Dm755 y700-gyro /usr/local/bin/y700-gyro

clean:
	rm -f y700-gyro

.PHONY: all install clean
