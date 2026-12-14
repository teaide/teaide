type time = No_time | Active_time
type reach = In_bar_only | Above_apps
type t = No_bar | Bar of { time : time; reach : reach }
