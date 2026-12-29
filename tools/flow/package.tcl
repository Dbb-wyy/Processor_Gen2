# Offline packaging only. The input is a copy of the selected standard bitstream.
write_cfgmem -format mcs -size 16 -interface SPIx1 -loadbit "up 0x0 davinci_soc.bit" -file standard.mcs
