# Builds aql_hwsim.ko against the running kernel, in the directory given by M.
KDIR ?= /lib/modules/$(shell uname -r)/build
obj-m := aql_hwsim.o
all:
	$(MAKE) -C $(KDIR) M=$(CURDIR) modules
