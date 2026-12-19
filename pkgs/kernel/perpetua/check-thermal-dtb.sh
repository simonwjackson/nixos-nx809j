# Sourced by the Perpetua kernel's postInstall with dtb set to the built
# board DTB and policy set to ./heat-policy.json. The heat policy of
# recompithecus/perpetuum pr/nx809j-case-thermal (denialwm/linux-perpetua
# PR): the board thermistors as zones, stock's case-temperature steps, the
# fan by case temperature and a 90 °C fan backstop on each cluster's LLC. A
# rebase that loses or changes any of it fails the build.
expect_fdt() {
  local type="$1" node="$2" property="$3" expected="$4" actual
  actual=$(fdtget -t "$type" "$dtb" "$node" "$property") && [ "$actual" = "$expected" ] || {
    printf '%s: expected %s = %s, got %s\n' "$node" "$property" "$expected" "$actual" >&2
    exit 1
  }
}

adc=/soc@0/arbiter@c400000/spmi@c426000/pmic@0/adc@9000
expect_fdt s "$adc" compatible 'qcom,spmi-adc5-gen4'
expect_fdt s "$adc" status okay
# SDAM write addresses and IRQs as the stock NX809J dtbo_a-26.dts has them.
expect_fdt x "$adc" reg '9000 9100'
expect_fdt x "$adc" interrupts '0 90 1 1 0 91 1 1'
adc_phandle=$(fdtget -t x "$dtb" "$adc" phandle)
for channel in 44 144 145; do
  expect_fdt x "$adc/channel@$channel" reg "$channel"
  expect_fdt x "$adc/channel@$channel" qcom,ratiometric ''
  expect_fdt u "$adc/channel@$channel" qcom,hw-settle-time 200
done

# Each zone reads its thermistor through a generic-adc-thermal sensor.
sensor_of() {
  local zone="$1" channel="$2" sensor
  sensor=$(fdtget -t x "$dtb" "/thermal-zones/$zone" thermal-sensors)
  for node in $(fdtget -l "$dtb" /); do
    [ "$(fdtget -t x "$dtb" "/$node" phandle 2>/dev/null)" = "$sensor" ] || continue
    expect_fdt s "/$node" compatible generic-adc-thermal
    expect_fdt x "/$node" io-channels "$adc_phandle $channel"
    return 0
  done
  echo "$zone: no sensor node with phandle $sensor" >&2
  exit 1
}
sensor_of skin-msm-thermal 144
sensor_of xo-thermal 44
sensor_of cam-flash-thermal 145
expect_fdt u /thermal-zones/xo-thermal/trips/xo-critical temperature 95000
expect_fdt u /thermal-zones/cam-flash-thermal/trips/cam-flash-critical temperature 125000

# The case zone: its trips in order (nx809j-fan-mode addresses them by
# index), each trip's temperature, hysteresis and type, and its one exact
# cooling state. heat-policy.json is the one copy of these values on this
# side; the service reads the same file.
cpu0=$(fdtget -t x "$dtb" /cpus/cpu@0 phandle)
cpu6=$(fdtget -t x "$dtb" /cpus/cpu@10000 phandle)
gpu=$(fdtget -t x "$dtb" /soc@0/gpu@3d00000 phandle)
fan=$(fdtget -t x "$dtb" /pwm-fan phandle)
skin=/thermal-zones/skin-msm-thermal
expect_fdt u $skin polling-delay 1000
expect_fdt u $skin polling-delay-passive 1000
expected_trips=$(jq -r '[.trips[].name] | join(" ")' "$policy")
actual_trips=$(fdtget -l "$dtb" $skin/trips | tr '\n' ' ' | sed 's/ $//')
[ "$actual_trips" = "$expected_trips" ] || {
  printf '%s/trips: expected %s, got %s\n' "$skin" "$expected_trips" "$actual_trips" >&2
  exit 1
}
device_phandle() {
  case "$1" in
    cpu0) echo "$cpu0" ;;
    cpu6) echo "$cpu6" ;;
    gpu) echo "$gpu" ;;
    fan) echo "$fan" ;;
    *)
      echo "heat-policy.json: unknown cooling device $1" >&2
      exit 1
      ;;
  esac
}
while read -r name temperature hysteresis type cooling; do
  expect_fdt u "$skin/trips/$name" temperature "$temperature"
  expect_fdt u "$skin/trips/$name" hysteresis "$hysteresis"
  expect_fdt s "$skin/trips/$name" type "$type"
  [ "$type" = critical ] && continue
  map=""
  for pair in ${cooling//,/ }; do
    state=$(printf '%x' "${pair#*=}")
    map="$map $(device_phandle "${pair%=*}") $state $state"
  done
  expect_fdt x "$skin/cooling-maps/$name" cooling-device "${map# }"
done < <(jq -r '.trips[] | [.name, .temperature, .hysteresis, .type,
  ((.cooling // {}) | to_entries | map("\(.key)=\(.value)") | join(","))] | @tsv' "$policy")

# The backstop: each cluster's LLC zone runs the fan at full speed from
# 90 °C. Not the core zones: one busy thread takes a core sensor past
# 100 °C within seconds while its LLC stays near 78 °C.
for c in 0-0 0-1 1-0 1-1; do
  expect_fdt u "/thermal-zones/cpullc-$c-thermal/trips/fan-backstop" temperature 90000
  expect_fdt s "/thermal-zones/cpullc-$c-thermal/trips/fan-backstop" type active
  expect_fdt x "/thermal-zones/cpullc-$c-thermal/cooling-maps/fan-backstop" cooling-device "$fan 15 15"
done
# The fan follows nothing else: the per-level maps on the prime core and the
# GPU are gone, and no other zone maps the fan.
for zone in $(fdtget -l "$dtb" /thermal-zones); do
  for map in $(fdtget -l "$dtb" "/thermal-zones/$zone/cooling-maps" 2>/dev/null); do
    devices=$(fdtget -t x "$dtb" "/thermal-zones/$zone/cooling-maps/$map" cooling-device)
    case " $devices " in
      *" $fan "*)
        case "$zone/$map" in
          skin-msm-thermal/fan[0-4] | cpullc-*-thermal/fan-backstop) ;;
          *)
            echo "$zone/$map: maps the fan outside the policy" >&2
            exit 1
            ;;
        esac
        ;;
    esac
  done
done
