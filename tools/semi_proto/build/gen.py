"""Generate the hwt_ semi prototype mod (light tractor, light 53 ft trailer,
single-body articulated unit) as JBeam/.pc/info files.

Run:  python gen.py
Writes into ../hwt_semi_proto/. Prints masses, axle loads and counts.

Coordinates are absolute (BeamNG: x+ left, y+ rear, z+ up). Node positions
for the stock look were measured from the stock us_semi t82_base and dryvan
53ft configs (numbers only; all structure here is new).
"""
import json, os, math, copy
from jbgen import Part, dumps_jbeam

# Render cut (2026-12-07 step 4): stock meshes that cannot be seen from a car (under the hood, inside the frame,
# behind the wheels) are not referenced. Triangle counts are the stock .dae counts. Render CPU was ~0.22-0.25 ms
# per rig, the main cost left. HWT_FULL_MESHES=1 builds with every mesh (for comparison).
HIDDEN_MESHES = {
    # tractor: engine bay
    'us_semi_engine', 'us_semi_transmission', 'us_semi_radiator', 'us_semi_radiator_shroud',
    'us_semi_radiator_mount_a', 'us_semi_radiator_mount_b', 'us_semi_engine_mount_R', 'us_semi_engine_mount_braket',
    'us_semi_hoodhinge', 'longnose_hoodlatch', 'us_semi_steeringbox',
    # tractor: frame and suspension internals
    'us_semi_cabsupport_F', 'us_semi_cabsupport_R', 'us_semi_framehorn_crossmember', 'us_semi_frame_crossmember_1',
    'us_semi_fueltank_M_straps_R', 'us_semi_bumper_F_support', 'us_semi_leaf_ubolt_single', 'us_semi_leaf_ubolt_F',
    'us_semi_axlediff_R_2', 'us_semi_hanger_single_1', 'us_semi_hanger_single_2', 'us_semi_hanger_F',
    'us_semi_shackle_F', 'us_semi_shockmount_b_F', 'us_semi_shock_a_F', 'us_semi_shock_b_F', 'us_semi_bumpstop_F',
    'us_semi_bumpstop_R_2', 'us_semi_tierod', 'us_semi_steeringarm_c', 'us_semi_fifthwheel_handle',
    'us_semi_fifthwheel_aircylinder',
    # tractor: behind the wheels
    'us_semi_axle_brakes_R_2', 'us_semi_axle_brakes_F', 'us_semi_brakedrum_F', 'us_semi_brakedrum_R',
    'us_semi_knuckle_FR', 'us_semi_knuckle_FL', 'steelwheel_12a_22x10_inner',
    # trailer: behind the wheels, inside the bogie
    'steelwheel_12a_22x10_inner_bare', 'bogie_brakes', 'bogie_drum', 'bogie_leaf_mount_M', 'bogie_centerblock',
    'trailer_lg_V2_electric_control',
}
FULL_MESHES = os.environ.get('HWT_FULL_MESHES') == '1'
# BARE_MESHES (bench floor test only, not a look anyone should ship): body shell, glass, lights, wheels and tyres;
# no frame, axles, fifth wheel, bogie, landing gear, tanks or mirrors. Tells how much render CPU is left that no
# mesh cut can remove.
BARE_MESHES = False
BARE_KEEP = ('longnose_daycab', 'longnose_hood_regular', 'longnose_door', 'longnose_window', 'longose_window',
             'longnose_headlight', 'longnose_turnsignal', 'us_semi_bumper_F', 'steelwheel_', 'tire_', 'dryvan_floor',
             'dryvan_wall', 'dryvan_roof', 'dryvan_front', 'dryvan_rearframe', 'dryvan_reardoor', 'shipping_container',
             'halogen_', 'us_truck_taillight')
_part_fb = Part.fb


def _fb_visible(self, mesh, *a, **k):
    if mesh in HIDDEN_MESHES and not FULL_MESHES:
        return None
    if BARE_MESHES and (not mesh.startswith(BARE_KEEP) or mesh.endswith('_inner') or mesh.endswith('_inner_bare')):
        return None
    return _part_fb(self, mesh, *a, **k)


Part.fb = _fb_visible

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, '..', 'hwt_semi_proto'))
FLT = 'FLT_MAX'
G = 9.81

NORMAL = dict(beamPrecompression=1, beamType='|NORMAL', beamLongBound=1, beamShortBound=1)


def bstd(P, spring, damp, deform, strength=FLT):
    P.bmod(beamSpring=spring, beamDamp=damp, beamDeform=deform, beamStrength=strength)


# ---------------------------------------------------------------------------
# shared: lights
# ---------------------------------------------------------------------------
def electrics_block(values):
    cv = {
        'lowhighbeam_filament': 'electrics.lowhighbeam * electrics.electricalLoadCoef',
        'lowhighbeam_filament_alt': '(electrics.lowhighbeam * 0.5 + electrics.highbeam) * electrics.electricalLoadCoef',
        'highbeam_filament': 'electrics.highbeam * electrics.electricalLoadCoef',
        'lowhighBrake_filament': '(electrics.lowhighbeam * 0.25  + electrics.brakelights * 0.75 ) * electrics.electricalLoadCoef',
        'signal_R_filament': 'electrics.signal_R * electrics.electricalLoadCoef',
        'signal_L_filament': 'electrics.signal_L * electrics.electricalLoadCoef',
        'lowhighSignal_R_filament': 'electrics.lowhighbeam_signal_R * electrics.electricalLoadCoef',
        'lowhighSignal_L_filament': 'electrics.lowhighbeam_signal_L * electrics.electricalLoadCoef',
        'lowhighBrakeSignal_R_filament': '(electrics.brakelight_signal_R * 0.75 + electrics.lowhighbeam * 0.25) * electrics.electricalLoadCoef',
        'lowhighBrakeSignal_L_filament': '(electrics.brakelight_signal_L * 0.75 + electrics.lowhighbeam * 0.25) * electrics.electricalLoadCoef',
        'reverselight_filament': 'electrics.reverse * electrics.electricalLoadCoef',
    }
    rows = [['electricsName', 'electricsFunction', 'electricsDefault']]
    sm = [['electricsName', 'smootherType', 'params']]
    for v in values:
        rows.append([v, cv[v], 0])
        sm.append([v, 'temporalNonLinear', [15, 15] if v.startswith('signal') else [10, 10]])
    return {'electrics': {'customValues': rows, 'smoothers': sm}}


def gm(fn, off, on, mx):
    return {'simpleFunction': fn, 'off': off, 'on': on, 'materialEmissiveScaling': {'on_max': mx}}


TRACTOR_GLOW = {
    'longnose_lowbeam': gm('lowhighbeam_filament', 'us_semi_lights', 'us_semi_lights_on_intense', 0.49),
    'longnose_lowbeam_glass': gm('lowhighbeam_filament', 'us_semi_lights_glass', 'us_semi_lights_glass_on_intense', 0.49),
    'longnose_highbeam': gm('highbeam_filament', 'us_semi_lights', 'us_semi_lights_on_intense', 1.0),
    'longnose_highbeam_glass': gm('highbeam_filament', 'us_semi_lights_glass', 'us_semi_lights_glass_on_intense', 1.0),
    'longnose_lowhighbeam': gm('lowhighbeam_filament_alt', 'us_semi_lights', 'us_semi_lights_on_intense', 1.0),
    'longnose_lowhighbeam_glass': gm('lowhighbeam_filament_alt', 'us_semi_lights_glass', 'us_semi_lights_glass_on_intense', 1.0),
    'longnose_signal_R': gm('lowhighSignal_R_filament', 'us_semi_lights', 'us_semi_lights_on', 0.49),
    'longnose_signal_R_glass': gm('lowhighSignal_R_filament', 'us_semi_lights_glass', 'us_semi_lights_glass_on', 0.49),
    'longnose_signal_L': gm('lowhighSignal_L_filament', 'us_semi_lights', 'us_semi_lights_on', 0.49),
    'longnose_signal_L_glass': gm('lowhighSignal_L_filament', 'us_semi_lights_glass', 'us_semi_lights_glass_on', 0.49),
    'us_trucklight_taillight': gm('lowhighBrake_filament', 'us_trucklight', 'us_trucklight_on_intense', 1.0),
    'us_trucklight_signal_R': gm('signal_R_filament', 'us_trucklight', 'us_trucklight_on_intense', 0.49),
    'us_trucklight_signal_L': gm('signal_L_filament', 'us_trucklight', 'us_trucklight_on_intense', 0.49),
    'us_trucklight_taillight_R': gm('lowhighBrakeSignal_R_filament', 'us_trucklight', 'us_trucklight_on_intense', 1.0),
    'us_trucklight_taillight_L': gm('lowhighBrakeSignal_L_filament', 'us_trucklight', 'us_trucklight_on_intense', 1.0),
    'us_trucklight_reverse': gm('reverselight_filament', 'us_trucklight', 'us_trucklight_on_intense', 0.49),
    'us_trucklight_plate': gm('lowhighbeam_filament', 'us_trucklight', 'us_trucklight_on_intense', 0.49),
    'us_trucklightglass_taillight': gm('lowhighBrake_filament', 'us_trucklightglass', 'us_trucklightglass_on_intense', 1.0),
    'us_trucklightglass_signal_R': gm('signal_R_filament', 'us_trucklightglass', 'us_trucklightglass_on_intense', 0.49),
    'us_trucklightglass_signal_L': gm('signal_L_filament', 'us_trucklightglass', 'us_trucklightglass_on_intense', 0.49),
    'us_trucklightglass_taillight_R': gm('lowhighBrakeSignal_R_filament', 'us_trucklightglass', 'us_trucklightglass_on_intense', 1.0),
    'us_trucklightglass_taillight_L': gm('lowhighBrakeSignal_L_filament', 'us_trucklightglass', 'us_trucklightglass_on_intense', 1.0),
    'us_trucklightglass_reverse': gm('reverselight_filament', 'us_trucklightglass', 'us_trucklightglass_on_intense', 0.49),
    'us_trucklightglass_plate': gm('lowhighbeam_filament', 'us_trucklightglass', 'us_trucklightglass_on_intense', 0.49),
}
TRACTOR_ELEC = ['lowhighbeam_filament', 'lowhighbeam_filament_alt', 'highbeam_filament', 'lowhighBrake_filament',
                'signal_R_filament', 'signal_L_filament', 'lowhighSignal_R_filament', 'lowhighSignal_L_filament',
                'lowhighBrakeSignal_R_filament', 'lowhighBrakeSignal_L_filament', 'reverselight_filament']

TRAILER_GLOW = {
    'halogen_utility_lights_lowhighBrakeSignal_L': gm('lowhighBrakeSignal_L_filament', 'halogen_utility_lights', 'halogen_utility_lights_on', 1.0),
    'halogen_utility_lightglass_lowhighBrakeSignal_L': gm('lowhighBrakeSignal_L_filament', 'halogen_utility_lightglass', 'halogen_utility_lightglass_on', 1.0),
    'halogen_utility_lights_lowhighBrakeSignal_R': gm('lowhighBrakeSignal_R_filament', 'halogen_utility_lights', 'halogen_utility_lights_on', 1.0),
    'halogen_utility_lightglass_lowhighBrakeSignal_R': gm('lowhighBrakeSignal_R_filament', 'halogen_utility_lightglass', 'halogen_utility_lightglass_on', 1.0),
    'halogen_utility_lights_lowhighbeam': gm('lowhighbeam_filament', 'halogen_utility_lights', 'halogen_utility_lights_on', 1.0),
    'halogen_utility_lightglass_lowhighbeam': gm('lowhighbeam_filament', 'halogen_utility_lightglass', 'halogen_utility_lightglass_on', 1.0),
    'halogen_utility_lights_lowhighSignal_R': gm('lowhighSignal_R_filament', 'halogen_utility_lights', 'halogen_utility_lights_on', 1.0),
    'halogen_utility_lightglass_lowhighSignal_R': gm('lowhighSignal_R_filament', 'halogen_utility_lightglass', 'halogen_utility_lightglass_on', 1.0),
    'halogen_utility_lights_lowhighSignal_L': gm('lowhighSignal_L_filament', 'halogen_utility_lights', 'halogen_utility_lights_on', 1.0),
    'halogen_utility_lightglass_lowhighSignal_L': gm('lowhighSignal_L_filament', 'halogen_utility_lightglass', 'halogen_utility_lightglass_on', 1.0),
}
TRAILER_ELEC = ['lowhighbeam_filament', 'lowhighSignal_R_filament', 'lowhighSignal_L_filament',
                'lowhighBrakeSignal_R_filament', 'lowhighBrakeSignal_L_filament']


def hub_settings(radius, width, offset, rays, tread, periph, reinf, side, nodew, brake, park):
    return [
        {'radius': radius}, {'hubRadius': radius}, {'hubWidth': width}, {'wheelOffset': offset},
        {'numRays': rays},
        {'hubTreadBeamSpring': tread[0], 'hubTreadBeamDamp': tread[1]},
        {'hubPeripheryBeamSpring': periph[0], 'hubPeripheryBeamDamp': periph[1]},
        {'hubReinfBeamSpring': reinf[0], 'hubReinfBeamDamp': reinf[1]},
        {'hubSideBeamSpring': side[0], 'hubSideBeamDamp': side[1]},
        {'hubNodeWeight': nodew},
        {'hubBeamDeform': 1200000, 'hubBeamStrength': FLT},
        {'brakeTorque': brake}, {'parkingTorque': park},
    ]


WHEEL_COMMON = [
    {'hasTire': False},
    {'enableHubcaps': False},
    {'triangleCollision': False},
    {'disableMeshBreaking': True, 'disableHubMeshBreaking': True},
    {'selfCollision': False}, {'collision': True},
    {'hubNodeMaterial': '|NM_RUBBER'}, {'hubFrictionCoef': 1.0},
    {'enableBrakeThermals': False}, {'brakeInputSplit': 1}, {'brakeSplitCoef': 1},
    # ABS the cheap way (wheels.lua's own per-wheel slip controller): tried 2026-12-07, off by default, see ABS_VAR.
    # $hwt_abs (config variable, 1 = on, default) so ABS on / off can be compared in one launch (2026-12-07 step 4)
    {'enableABS': '$=$hwt_abs > 0'}, {'absSlipRatioTarget': '$hwt_slip'},
    {'treadCoef': 1.0}, {'softnessCoef': 0.6},
    # brake hold stiffness (wheels.lua: setBrakeSpring(max(brakeTorque, parkingTorque) * brakeSpring), default 10);
    # stock us_semi brakes use 150-200. $hwt_bspring, default 10 = as driven so far (2026-12-07 day: the light pair
    # shakes in the last 15 km/h of a full stop; hwt_light2 tries 150)
    {'brakeSpring': '$hwt_bspring'},
]


# ---------------------------------------------------------------------------
# tractor (t82-style conventional day cab, 4x2)
# ---------------------------------------------------------------------------
FRAME_ST = [  # y, half width, z top, z bottom, extra kg per node (engine, tanks)
    (-1.90, 0.50, 0.73, 0.40, 100),
    (-1.184, 0.434, 0.86, 0.58, 100),
    (-0.60, 0.434, 0.95, 0.69, 100),
    (0.30, 0.434, 0.95, 0.69, 40),
    (1.395, 0.434, 0.95, 0.69, 60),
    (2.46, 0.434, 0.95, 0.69, 0),
    (3.198, 0.434, 0.95, 0.69, 0),
    (3.762, 0.434, 0.95, 0.69, 0),
    (4.18, 0.434, 0.84, 0.69, 0),
]
Y_FA, Y_RA = -1.2, 3.333
K_FRONT, K_REAR = 300000, 700000      # N/m per side
KINGPIN_LOAD = 2700.0                 # kg, empty 53 ft van on the fifth wheel (design point)


def ftop(i, s):
    return ('fws2' + s) if i == 6 else 'hf%dt%s' % (i, s)


def fbot(i, s):
    return 'hf%db%s' % (i, s)


def tractor(P, prm, articulated=False):
    """Fill Part P with the tractor. prm: frame_w, dF, dR (spring preloads)."""
    fw = prm['frame_w']
    # ------------------------------------------------------------- nodes
    P.nmod(frictionCoef=0.5)
    P.nmod(nodeMaterial='|NM_METAL')
    P.nmod(collision=True)
    P.nmod(selfCollision=False)
    # frame
    P.nmod(group=['hwt_frame'])
    for i, (y, x, zt, zb, ex) in enumerate(FRAME_ST):
        w = round(fw + ex, 2)
        if i == 6:
            # fifth wheel stand bottom rail nodes are the frame top here
            P.sym('fws2', x, y, zt, {'nodeWeight': w + 20, 'group': ['hwt_frame', 'hwt_fw_stand']})
        else:
            P.sym('hf%dt' % i, x, y, zt, {'nodeWeight': w})
        P.sym('hf%db' % i, x, y, zb, {'nodeWeight': w})
    # fifth wheel stand (stock positions)
    P.nmod(group=['hwt_frame', 'hwt_fw_stand'])
    P.sym('fws1', 0.434, 2.8668, 0.95, {'nodeWeight': 35})
    P.sym('fws3', 0.434, 3.6057, 0.95, {'nodeWeight': 35})
    P.nmod(group=['hwt_fw_stand'])
    P.sym('fws4', 0.40, 3.198, 1.062, {'nodeWeight': 30})
    P.sym('fws5', 0.434, 3.198, 0.80, {'nodeWeight': 30})
    # fifth wheel plate and kingpin axis (stock positions, heavy coupler nodes)
    P.nmod(group=['hwt_fw_plate'])
    P.nmod(frictionCoef=0.1)
    P.node('fwk1', 0.0, 3.198, 1.137, {'nodeWeight': 50})
    if articulated:
        # hinge: the trailer box is beamed to fwk1/fwk2 directly
        P.node('fwk2', 0.0, 3.198, 1.007, {'nodeWeight': 60})
    else:
        P.node('fwk2', 0.0, 3.198, 1.007, {'nodeWeight': 60, 'couplerTag': 'fifthwheel_v2', 'importElectrics': [],
                                          'couplerLock': True, 'couplerStrength': 10000000,
                                          'couplerRadius': 0.1, 'couplerLatchSpeed': 0.7})
    P.sym('ifwk1', 0.02, 3.1657, 1.137, {'nodeWeight': 10})
    P.sym('ifwk2', 0.02, 3.1657, 0.992, {'nodeWeight': 10})
    P.sym('fw1', 0.25, 2.865, 1.142, {'nodeWeight': 20})
    P.sym('fw2', 0.37, 3.30, 1.142, {'nodeWeight': 20})
    P.sym('fw3', 0.27, 3.58, 1.057, {'nodeWeight': 15})
    P.sym('fw13', 0.27, 3.58, 0.92, {'nodeWeight': 5})
    P.node('fwRig1', 0.0, 3.198, 0.85, {'nodeWeight': 30})
    # tilt-lock jaws (stand side). Left open: no tiltLocks controller (stock default state)
    P.nmod(group=['hwt_fw_stand'])
    P.sym('fwL1', 0.25, 2.865, 1.142, {'nodeWeight': 5})
    P.sym('fwL3', 0.27, 3.58, 1.057, {'nodeWeight': 5})
    P.nmod(frictionCoef=0.5)

    # cab (day cab shell, one rigid cage)
    P.nmod(group=['hwt_cab'])
    P.nmod(nodeWeight=42)
    P.sym('c1', 0.81, -0.28, 1.03)
    P.sym('c2', 0.88, 0.49, 1.03)
    P.sym('c3', 0.92, 1.32, 1.03)
    P.node('c1c', 0.0, -0.28, 1.03)
    P.node('c3c', 0.0, 1.32, 1.03)
    P.sym('c4', 0.81, -0.27, 1.92)
    P.sym('c5', 0.90, 0.55, 1.98)
    P.sym('c6', 0.92, 1.32, 2.01)
    P.node('c4c', 0.0, -0.27, 1.98)
    P.sym('c7', 0.84, 0.20, 2.64)
    P.sym('c8', 0.89, 1.32, 2.67)
    P.node('c7c', 0.0, 0.07, 2.64)
    P.node('c8c', 0.0, 1.32, 2.67)
    cab = [n for n in P.pos if n.startswith('c') and n[1].isdigit()]

    # hood + fenders (one rigid tilt hood, fixed)
    P.nmod(group=['hwt_hood'])
    P.nmod(nodeWeight=12)
    P.sym('h1', 0.52, -1.95, 1.83)
    P.node('h1c', 0.0, -1.95, 1.88)
    P.sym('h16', 0.54, -1.93, 0.81)
    P.sym('fe1', 1.14, -1.92, 0.77)
    P.sym('fe8', 0.99, -1.92, 1.16)
    P.sym('h3', 0.71, -1.18, 1.90)
    P.node('h3c', 0.0, -1.18, 1.96)
    P.sym('fe3', 1.22, -1.19, 1.19)
    P.sym('h5', 0.81, -0.31, 1.92)
    P.node('h5c', 0.0, -0.31, 1.98)
    P.sym('fe4', 1.14, -0.73, 1.21)
    P.sym('fe6', 1.14, -0.39, 0.41)
    hood = [n for n in P.pos if n.startswith(('h1', 'h3', 'h5', 'h16', 'fe'))]

    # front bumper (breakable bolt-on)
    P.nmod(group=['hwt_bumper'])
    P.nmod(nodeWeight=15)
    P.sym('bu1', 1.20, -2.00, 0.72)
    P.sym('bu2', 1.20, -2.00, 0.30)
    P.node('bu1c', 0.0, -2.00, 0.72)
    P.node('bu2c', 0.0, -2.00, 0.30)
    bumper = [n for n in P.pos if n.startswith('bu')]

    # front beam axle
    P.nmod(group=['hwt_axle_F'])
    P.sym('fa1', 0.50, -1.37, 0.26, {'nodeWeight': 30})
    P.sym('fa2', 0.50, -1.06, 0.26, {'nodeWeight': 30})
    P.sym('fa7', 0.50, -1.20, 0.50, {'nodeWeight': 30})
    P.sym('fa4', 0.89, -1.205, 0.24, {'nodeWeight': 30})   # lower kingpin
    P.sym('fa5', 0.87, -1.195, 0.66, {'nodeWeight': 30})   # upper kingpin
    P.node('fsa', -0.25, -1.028, 0.28, {'nodeWeight': 25})  # steering hydro anchor
    # knuckles
    for s, sg in (('r', -1), ('l', 1)):
        P.nmod(group=['hwt_knuckle_F' + s.upper()])
        P.node('fa6' + s, sg * 0.856, -1.028, 0.28, {'nodeWeight': 10})   # steering arm end
        P.node('fwh1' + s, sg * 0.815, -1.20, 0.45, {'nodeWeight': 25})   # wheel axis, inner
        P.node('fwh2' + s, sg * 1.185, -1.20, 0.45, {'nodeWeight': 25})   # wheel axis, outer

    # rear drive axle (single, wide wheels)
    P.nmod(group=['hwt_axle_R'])
    P.sym('ra1', 0.80, 3.10, 0.32, {'nodeWeight': 60})
    P.sym('ra2', 0.80, 3.55, 0.32, {'nodeWeight': 60})
    P.sym('ra3', 0.80, 3.333, 0.69, {'nodeWeight': 60})
    P.node('ra4', 0.0, 3.333, 0.67, {'nodeWeight': 80})
    P.node('ra5', 0.0, 3.333, 0.21, {'nodeWeight': 80})
    P.sym('rwh1', 1.235, 3.333, 0.449, {'nodeWeight': 40})   # wheel axis, outer
    P.sym('rwh2', 0.65, 3.333, 0.449, {'nodeWeight': 40})    # wheel axis, inner
    # rear spring hangers / link brackets on the frame
    P.nmod(group=['hwt_frame'])
    P.sym('hrs', 0.80, 3.333, 1.00, {'nodeWeight': 20})
    P.sym('hrb', 0.80, 2.55, 0.50, {'nodeWeight': 20})
    P.nmod(group='')

    frame = [n for n in P.pos if n.startswith(('hf', 'fws1', 'fws2', 'fws3', 'hrs', 'hrb'))]
    st = lambda i: [ftop(i, 'l'), ftop(i, 'r'), fbot(i, 'l'), fbot(i, 'r')]

    # ------------------------------------------------------------- beams
    P.bmod(**NORMAL)
    # frame ladder
    bstd(P, 30000000, 800, 600000)
    for i in range(len(FRAME_ST)):
        tl, tr, bl, br = st(i)
        for a, b in ((tl, tr), (bl, br), (tl, bl), (tr, br), (tl, br), (tr, bl)):
            P.beam_once(a, b)
        if i + 1 < len(FRAME_ST):
            tl2, tr2, bl2, br2 = st(i + 1)
            for a, b in ((tl, tl2), (tr, tr2), (bl, bl2), (br, br2), (tl, bl2), (bl, tl2), (tr, br2), (br, tr2),
                         (tl, tr2), (tr, tl2), (bl, br2), (br, bl2)):
                P.beam_once(a, b)
    bstd(P, 15000000, 400, 600000)
    P.connect(['fws1l', 'fws1r'], st(5) + st(6), 1.2)
    P.connect(['fws3l', 'fws3r'], st(6) + st(7), 1.2)
    P.beam_once('fws1l', 'fws1r')
    P.beam_once('fws3l', 'fws3r')
    # rear hangers
    bstd(P, 25000000, 600, 600000)
    P.connect(['hrsl', 'hrsr'], st(6) + st(7) + ['fws3l', 'fws3r'], 1.3)
    P.connect(['hrbl', 'hrbr'], st(5) + st(6) + ['fws1l', 'fws1r'], 1.3)

    # cab cage and mounts
    bstd(P, 15000000, 400, 250000)
    P.brace(cab, 1.75)
    P.connect([n for n in cab if P.pos[n][2] < 1.1], st(2) + st(3) + st(4), 1.35)
    # hood cage and mounts
    bstd(P, 5000000, 200, 150000)
    P.brace(hood, 1.25)
    P.connect(hood, st(0) + st(1) + st(2) + ['c1l', 'c1r', 'c1c', 'c4l', 'c4r', 'c4c'], 1.1, dmin=0.1)
    # bumper
    bstd(P, 5000000, 200, 150000)
    P.brace(bumper, 1.5)
    P.bmod(breakGroup='hwt_bumper')
    bstd(P, 5000000, 200, 150000, 450000)
    P.connect(bumper, st(0) + ['fe1l', 'fe1r', 'h16l', 'h16r'], 0.95)
    P.bmod(breakGroup='')

    # front axle body
    bstd(P, 20000000, 500, 1000000)
    axF = ['fa1l', 'fa1r', 'fa2l', 'fa2r', 'fa7l', 'fa7r', 'fa4l', 'fa4r', 'fa5l', 'fa5r', 'fsa']
    P.brace(axF, 2.1)
    # knuckles: only to the kingpin pair so they turn about it
    for s in 'rl':
        P.beam('fwh1' + s, 'fa4' + s, {'name': 'axle_F' + s.upper()})
        P.brace(['fwh1' + s, 'fwh2' + s, 'fa6' + s, 'fa4' + s, 'fa5' + s], 1.0)
    # tie rod
    P.beam('fa6l', 'fa6r')

    # front suspension: springs+dampers, bump stops, 4 links + panhard
    P.bmod(beamDeform=FLT, beamStrength=FLT)
    P.bmod(beamSpring=K_FRONT, beamDamp='$hwt_fdamp')   # 9000 (config variable since 2026-12-07 step 4)
    for s in 'rl':
        P.beam('fa7' + s, ftop(1, s), {'precompressionRange': round(prm['dF'], 4)})
    P.bmod(beamType='|BOUNDED', beamLongBound=1, beamShortBound=1)
    P.bmod(beamSpring=0, beamDamp=0, beamLimitSpring=3000000, beamLimitDamp=20000)
    for s in 'rl':
        P.beam('fa7' + s, ftop(1, s), {'longBoundRange': 0.10, 'shortBoundRange': 0.08, 'boundZone': 0.03})
    P.bmod(**NORMAL)
    P.bmod(beamSpring=15000000, beamDamp=300, beamDeform=FLT, beamStrength=FLT)
    for s in 'rl':
        P.beam('fa1' + s, fbot(0, s))
        P.beam('fa7' + s, ftop(0, s))
    P.beam('fa7r', fbot(1, 'l'))   # panhard

    # rear axle body
    bstd(P, 30000000, 600, 1500000)
    P.beam('rwh2r', 'ra1r', {'name': 'axle_RR'})
    P.beam('rwh2l', 'ra1l', {'name': 'axle_RL'})
    axR = ['ra1l', 'ra1r', 'ra2l', 'ra2r', 'ra3l', 'ra3r', 'ra4', 'ra5', 'rwh1l', 'rwh1r', 'rwh2l', 'rwh2r']
    P.brace(axR, 2.6)
    # rear suspension: springs+dampers, bump stops, 2 lower links + V upper link
    P.bmod(beamDeform=FLT, beamStrength=FLT)
    P.bmod(beamSpring=K_REAR, beamDamp='$hwt_rdamp')   # 15000 (config variable since 2026-12-07 day)
    for s in 'rl':
        P.beam('ra3' + s, 'hrs' + s, {'precompressionRange': round(prm['dR'], 4)})
    P.bmod(beamType='|BOUNDED', beamLongBound=1, beamShortBound=1)
    P.bmod(beamSpring=0, beamDamp=0, beamLimitSpring=5000000, beamLimitDamp=30000)
    for s in 'rl':
        P.beam('ra3' + s, 'hrs' + s, {'longBoundRange': 0.10, 'shortBoundRange': 0.08, 'boundZone': 0.03})
    P.bmod(**NORMAL)
    P.bmod(beamSpring=20000000, beamDamp=400, beamDeform=FLT, beamStrength=FLT)
    for s in 'rl':
        P.beam('ra1' + s, 'hrb' + s)
    P.beam('ra4', ftop(5, 'l'))
    P.beam('ra4', ftop(5, 'r'))

    # fifth wheel (stock layout, own beams; stand fixed to the frame, no slider)
    P.bmod(beamSpring=42100100, beamDamp=100, beamDeform=350000, beamStrength=FLT)
    for s in 'rl':
        for a, b in (('fws4', 'fws2'), ('fws5', 'fws2'), ('fws4', 'fws5')):
            P.beam_once(a + s, b + s)
    P.bmod(beamSpring=35100100, beamDamp=100)
    for s in 'rl':
        for a, b in (('fws4', 'fws1'), ('fws4', 'fws3'), ('fws5', 'fws1'), ('fws5', 'fws3')):
            P.beam_once(a + s, b + s)
    P.bmod(beamSpring=16001000, beamDamp=100)
    for a, b in (('fws1l', 'fws2l'), ('fws1r', 'fws2r'), ('fws2r', 'fws3r'), ('fws2l', 'fws3l'),
                 ('fws4l', 'fws4r'), ('fws1l', 'fws2r'), ('fws1r', 'fws2l'), ('fws2l', 'fws3r'), ('fws2r', 'fws3l'),
                 ('fws4l', 'fws1r'), ('fws4r', 'fws1l'), ('fws4r', 'fws3l'), ('fws3r', 'fws4l'), ('fws4l', 'fws2r'),
                 ('fws5r', 'fws5l'), ('fws5r', 'fws1l'), ('fws5l', 'fws1r'), ('fws5r', 'fws2l'), ('fws5l', 'fws2r'),
                 ('fws5r', 'fws3l'), ('fws5l', 'fws3r')):
        P.beam_once(a, b)
    P.bmod(beamSpring=10100100, beamDamp=100)
    for s, o in (('r', 'l'), ('l', 'r')):
        for a, b in (('fwL1' + s, 'fws1' + s), ('fwL3' + s, 'fws3' + s), ('fwL1' + s, 'fws2' + s),
                     ('fwL3' + s, 'fws2' + s), ('fwL1' + s, 'fws1' + o), ('fwL3' + s, 'fws3' + o),
                     ('fwL1' + s, 'fws5' + s), ('fwL3' + s, 'fws5' + s)):
            P.beam_once(a, b)
    P.bmod(beamSpring=30001000, beamDamp=500)
    for a, b in (('fw1r', 'fw1l'), ('fw3r', 'fw3l'), ('fw3r', 'fwk1'), ('fw3l', 'fwk1')):
        P.beam_once(a, b)
    for s in 'rl':
        for a, b in (('fw1', 'fw2'), ('fw2', 'fw3'), ('fw2', 'fws4'), ('fw1', 'fws4'), ('fws4', 'fw3')):
            P.beam_once(a + s, b + s)
    P.bmod(beamSpring=10001000, beamDamp=500)
    for s in 'rl':
        for a, b in (('fw13', 'fws3'), ('fw13', 'fws2'), ('fw13', 'fws4'), ('fw13', 'fwL3')):
            P.beam_once(a + s, b + s)
        for a, b in (('fw1', 'fwk1'), ('fw2', 'fwk1'), ('fws4', 'fwk1'), ('fw1', 'fwk2'), ('fw2', 'fwk2'), ('fw3', 'fwk2')):
            P.beam_once(a + s, b)
    P.beam_once('fw13r', 'fw13l')
    P.bmod(beamSpring=18001000, beamDamp=500)
    for s in 'rl':
        for a, b in (('ifwk1', 'fwk1'), ('ifwk2', 'fwk2'), ('ifwk1', 'fwk2'), ('ifwk2', 'fwk1')):
            P.beam_once(a + s, b)
        P.beam_once('ifwk1' + s, 'fw2' + s)
        P.beam_once('ifwk2' + s, 'fw2' + s)
        for o in 'rl':
            P.beam_once('ifwk1' + s, 'fw1' + o)
            P.beam_once('ifwk2' + s, 'fw1' + o)
    P.bmod(beamSpring=25001000, beamDamp=500)
    for n in ('fws4l', 'fws4r', 'fw3l', 'fw3r', 'fw2l', 'fw2r', 'fw1l', 'fw1r', 'fwk1', 'fwk2'):
        P.beam_once('fwRig1', n)
    P.bmod(beamSpring=0, beamDamp=1500)
    for s in 'rl':
        P.beam('fw1' + s, 'fws5' + s)
        P.beam('fw2' + s, 'fws5' + s)
    # plate rocking limiters (stock values; wider for the articulated body)
    lim_rear, lim_front = (0.30, 0.75) if articulated else (0.57, 0.95)
    P.bmod(beamPrecompression=lim_rear, beamType='|SUPPORT', beamLongBound=20)
    P.bmod(beamSpring=1501000, beamDamp=1050)
    P.beam('fw3l', 'fw13l')
    P.beam('fw3r', 'fw13r')
    P.bmod(beamPrecompression=lim_front, beamType='|SUPPORT', beamLongBound=20)
    P.beam('fw1l', 'fws5l')
    P.beam('fw1r', 'fws5r')
    P.bmod(**NORMAL)

    # ------------------------------------------------------------- triangles
    P.tmod(dragCoef=10)
    P.tmod(group='hwt_cab')
    cc = P.centre(cab)
    for s, o in (('l', 'r'), ('r', 'l')):
        c = lambda n: n + s
        P.quad(c('c1'), c('c2'), c('c5'), c('c4'), cc)
        P.quad(c('c2'), c('c3'), c('c6'), c('c5'), cc)
        P.tri(c('c4'), c('c5'), c('c7'), cc)
        P.quad(c('c5'), c('c6'), c('c8'), c('c7'), cc)
        P.quad(c('c7'), c('c8'), 'c8c', 'c7c', cc)
        P.quad(c('c4'), c('c7'), 'c7c', 'c4c', cc)
    P.quad('c3l', 'c6l', 'c6r', 'c3r', cc)
    P.quad('c6l', 'c8l', 'c8r', 'c6r', cc)
    P.tmod(group='hwt_hood')
    hc = P.centre(hood)
    for s in 'lr':
        c = lambda n: n + s
        P.quad(c('h1'), c('h3'), 'h3c', 'h1c', hc)
        P.quad(c('h3'), c('h5'), 'h5c', 'h3c', hc)
        P.quad(c('h1'), c('fe8'), c('fe3'), c('h3'), hc)
        P.quad(c('h3'), c('fe3'), c('fe4'), c('h5'), hc)
        P.quad(c('fe1'), c('fe8'), c('h1'), c('h16'), hc)
        P.tri(c('fe1'), c('fe3'), c('fe8'), hc)
        P.tri(c('fe3'), c('fe6'), c('fe4'), hc)
    P.quad('h16l', 'h1l', 'h1c', 'h16r', hc)
    P.tri('h16r', 'h1c', 'h1r', hc)
    P.tmod(group='hwt_bumper')
    bc = [0.0, -1.5, 0.5]
    P.quad('bu2l', 'bu1l', 'bu1c', 'bu2c', bc)
    P.quad('bu2r', 'bu1r', 'bu1c', 'bu2c', bc)
    # fifth wheel plate surface, kingpin guide V and ramp (stock layout)
    P.tmod(dragCoef=3)
    P.tmod(group='hwt_fifthwheel')
    P.tmod(groundModel='metal')
    for t in (['fw2r', 'fw1r', 'ifwk1r'], ['ifwk1r', 'fw1r', 'fw1l'], ['fw1l', 'ifwk1l', 'ifwk1r'],
              ['fw1l', 'fw2l', 'ifwk1l'], ['ifwk1l', 'fw2l', 'fw3l'], ['ifwk1r', 'fw3r', 'fw2r'],
              ['fw3l', 'fw2l', 'fws4l'], ['fw2l', 'fw1l', 'fws4l'], ['fw2r', 'fw3r', 'fws4r'], ['fws4r', 'fw1r', 'fw2r'],
              ['ifwk1l', 'fw3l', 'ifwk2l'], ['ifwk2l', 'ifwk2r', 'ifwk1l'], ['ifwk1l', 'ifwk2r', 'ifwk1r'],
              ['ifwk1r', 'ifwk2r', 'fw3r'], ['fw1r', 'fws1r', 'fw1l'], ['fw1l', 'fws1r', 'fws1l']):
        P.tris.append(t)
    P.tmod(groundModel='')
    P.tmod(group='')

    return dict(cab=cab, hood=hood, bumper=bumper, frame=frame)


def tractor_flex(P):
    Y = (0.0, 2.05, 0.0)
    for m in ('us_semi_frame_front_conv_S', 'us_semi_framehorn', 'us_semi_framehorn_crossmember',
              'us_semi_cabsupport_F', 'us_semi_cabsupport_R', 'us_semi_hoodhinge', 'us_semi_engine_mount_braket',
              'us_semi_engine_mount_R', 'us_semi_radiator_mount_a', 'us_semi_radiator_mount_b', 'us_semi_radiator',
              'us_semi_radiator_shroud', 'us_semi_engine', 'us_semi_transmission', 'us_semi_steeringbox',
              'us_semi_hanger_F', 'us_semi_shackle_F', 'us_semi_shockmount_b_F', 'us_semi_shock_b_F',
              'us_semi_bumpstop_F'):
        P.fb(m, ['hwt_frame'], Y)
    P.fb('us_semi_frame_mid_S', ['hwt_frame'])
    P.fb('us_semi_frame_end_slope_S', ['hwt_frame'], (0, -5.09, 0))
    P.fb('us_semi_frame_slopeend', ['hwt_frame'], (0, -5.09, 0))
    for y in (1.0, 2.7, 3.7):
        P.fb('us_semi_frame_crossmember_1', ['hwt_frame'], (0, y, 0))
    P.fb('us_semi_fueltank_M_R', ['hwt_frame'], (0, 1.75, 0))
    P.fb('us_semi_fueltank_M_straps_R', ['hwt_frame'], (0, 1.75, 0))
    P.fb('us_semi_air_tank_conv', ['hwt_frame'], (0, -1.62, 0))
    # cab
    for m in ('longnose_daycab', 'longnose_daycab_vents', 'longnose_daycab_split_window',
              'longnose_daycab_rearpanel_window', 'longnose_side_rails', 'longnose_window_rear',
              'longnose_door_R', 'longnose_door_L', 'longnose_window_door_R_a', 'longose_window_door_R_b',
              'longnose_window_door_L_a', 'longose_window_door_L_b', 'longnose_mirror_R', 'longnose_mirror_R_spot',
              'longnose_mirror_R_arms', 'longnose_mirror_R_support', 'longnose_mirror_L', 'longnose_mirror_L_spot',
              'longnose_mirror_L_arms', 'longnose_mirror_L_support', 'longnose_dual_window_R',
              'longnose_dual_window_L', 'longnose_wiper_R', 'longnose_wiper_L',
              'longnose_exhaust_support_brackets_R', 'longnose_exhaust_support_brackets_cab_R',
              'longnose_exhaust_elbow_R', 'longnose_no_muffler_R', 'longnose_tip_flattop_R'):
        P.fb(m, ['hwt_cab'], Y)
    # hood
    for m in ('longnose_hood_regular', 'longnose_hoodlatch', 'longnose_hood_badges', 'longnose_hood_regular_grille',
              'longnose_hood_regular_grille_insert', 'longnose_headlight_square_R',
              'longnose_headlight_square_R_light', 'longnose_headlight_square_R_glass',
              'longnose_headlight_square_L', 'longnose_headlight_square_L_light',
              'longnose_headlight_square_L_glass', 'longnose_turnsignal_FR', 'longnose_turnsignal_FR_light',
              'longnose_turnsignal_FR_glass', 'longnose_turnsignal_FL', 'longnose_turnsignal_FL_light',
              'longnose_turnsignal_FL_glass'):
        P.fb(m, ['hwt_hood'], Y)
    # bumper
    P.fb('us_semi_bumper_F', ['hwt_bumper'], (0, 0.3, 0))
    P.fb('us_semi_bumper_F_support', ['hwt_bumper'], (0, 0.3, 0))
    P.fb('licenseplate', ['hwt_bumper'], (0, -2.0, 0.5), (0, 0, 0), (1, 1, 1))
    # front axle, knuckles, steering, springs
    P.fb('us_semi_beamaxle_F', ['hwt_axle_F'], Y)
    P.fb('us_semi_leaf_ubolt_F', ['hwt_axle_F'], Y)
    P.fb('us_semi_knuckle_FR', ['hwt_knuckle_FR'], Y)
    P.fb('us_semi_knuckle_FL', ['hwt_knuckle_FL'], Y)
    P.fb('us_semi_axle_brakes_F', ['hwt_knuckle_FR', 'hwt_knuckle_FL'], Y)
    P.fb('us_semi_tierod', ['hwt_knuckle_FR', 'hwt_knuckle_FL'], Y)
    P.fb('us_semi_steeringarm_c', ['hwt_knuckle_FL'], Y)
    P.fb('us_semi_leaf_F', ['hwt_axle_F', 'hwt_frame'], Y)
    P.fb('us_semi_shock_a_F', ['hwt_axle_F'], Y)
    # rear axle
    R = (0, -1.329, 0)
    for m in ('us_semi_axle_R_2', 'us_semi_axlediff_R_2', 'us_semi_leaf_ubolt_single', 'us_semi_axle_brakes_R_2'):
        P.fb(m, ['hwt_axle_R'], R)
    P.fb('us_semi_leaf_single', ['hwt_axle_R', 'hwt_frame'], R)
    P.fb('us_semi_hanger_single_1', ['hwt_frame'], R)
    P.fb('us_semi_hanger_single_2', ['hwt_frame'], R)
    P.fb('us_semi_bumpstop_R_2', ['hwt_frame'], R)
    # wheels (bound to the rotating hub nodes)
    for s, sg, rr, rt in (('R', -1, 180, 0), ('L', 1, 0, 180)):
        g = ['hwt_wheel_F' + s]
        for m in ('us_semi_hub_F', 'us_semi_hub_bolts_F', 'us_semi_brakedrum_F'):
            P.fb(m, g, (sg * 1.0654, -1.2, 0.45), (0, 0, rr), (1, 1, 1))
        P.fb('steelwheel_12a_22x10', g, (sg * 1.0304, -1.2, 0.45), (0, 0, rr), (1, 1, 1))
        P.fb('tire_02c_22x10_40', g, (sg * 1.0304, -1.2, 0.45), (0, 0, rt), (1, 1, 1))
    for s, sg, rr in (('R', -1, 180), ('L', 1, 0)):
        g = ['hwt_wheel_R' + s]
        for m in ('us_semi_hub_R', 'us_semi_hub_bolts_R', 'us_semi_brakedrum_R'):
            P.fb(m, g, (sg * 0.748, 3.333, 0.449), (0, 0, rr), (1, 1, 1))
        P.fb('steelwheel_12a_22x10_inner', g, (sg * 0.7771, 3.333, 0.449), (0, 0, rr), (1, 1, 1))
        P.fb('steelwheel_12a_22x10_outer', g, (sg * 1.1071, 3.333, 0.449), (0, 0, rr), (1, 1, 1))
        P.fb('tire_02a_22x10_41', g, (sg * 0.7771, 3.333, 0.449), (0, 0, rr), (1, 1, 1))
        P.fb('tire_02a_22x10_41', g, (sg * 1.1071, 3.333, 0.449), (0, 0, rr), (1, 1, 1))
    # fifth wheel
    P.fb('us_semi_fifthwheelbase_S', ['hwt_frame'], (0, -0.8, 0))
    P.fb('us_semi_fifthwheel_stand_LP', ['hwt_fw_stand'], (0, -0.7933, 0))
    for m in ('us_semi_fifthwheel_handle', 'us_semi_fifthwheel_stand', 'us_semi_fifthwheel_aircylinder'):
        P.fb(m, ['hwt_fw_plate'], (0, -0.7933, 0))
    # tail lights and rear plate
    P.fb('us_truck_taillightbracket_R', ['hwt_frame'], (-0.28, 4.11, 0.56), (0, -90, 180), (1, 1, 1))
    P.fb('us_truck_taillight_R', ['hwt_frame'], (-0.28, 4.11, 0.545), (0, 0, 180), (1, 1, 1))
    P.fb('us_truck_taillightglass_R', ['hwt_frame'], (-0.28, 4.11, 0.545), (0, 0, 180), (1, 1, 1))
    P.fb('us_truck_taillightbracket_L', ['hwt_frame'], (0.28, 4.11, 0.56), (0, 90, 180), (1, 1, 1))
    P.fb('us_truck_taillight_L', ['hwt_frame'], (0.28, 4.11, 0.545), (0, 0, 180), (1, 1, 1))
    P.fb('us_truck_taillightglass_L', ['hwt_frame'], (0.28, 4.11, 0.545), (0, 0, 180), (1, 1, 1))
    P.fb('licenseplate', ['hwt_frame'], (0, 4.095, 0.56), (0, 0, 180), (1, 1, 1))
    P.fb('us_truck_plateholder_standalone', ['hwt_frame'], (0, 4.11, 0.78), (0, 0, 180), (1, 1, 1))


def tractor_wheels(extra_rows=None):
    rows = [['name', 'hubGroup', 'group', 'node1:', 'node2:', 'nodeS', 'nodeArm:', 'wheelDir']] + copy.deepcopy(WHEEL_COMMON)
    # steer axle: 10 rays, 0.52 m, single tyre
    rows += hub_settings(0.52, 0.255, -0.03, 10, (2500000, 900), (2100000, 900), (1300000, 2500), (1800000, 1200),
                         4.0, '$hwt_bf', 0)   # front 10000 Nm without ABS locked the light nose under full brake: the cab
                                         # yawed +-15 deg/s at 0.2 s period below 35 km/h (in game 2026-12-07 02:08);
                                         # 7500: 10-11 deg/s, stops 5-9 % longer than stock. With the brake reaction
                                         # moved off the steering arm (below) 10000 is fine: see BF_VAR.
    for s, d in (('R', 1), ('L', -1)):
        l = s.lower()
        rows.append({'axleBeams': ['axle_F' + s]})
        # brake / drive reaction on the kingpin pair (fa4 lower, fa5 upper), as stock reacts it on the knuckle. Until
        # 2026-12-07 step 4 nodeArm and torqueArm were fa6, the 10 kg steering-arm end 0.18 m behind the kingpin: the
        # brake torque pushed the steering arm and the cab shook in yaw (+-7 deg/s, max 11-15 deg/s, stock 3.7).
        rows.append(['F' + s, 'hwt_wheel_F' + s, 'hwt_tire_F' + s, 'fwh2' + l, 'fwh1' + l, 9999, 'fa4' + l, d,
                     {'torqueCoupling:': 'fa4' + l, 'torqueArm:': 'fa5' + l,
                      'steerAxisUp:': 'fa5' + l, 'steerAxisDown:': 'fa4' + l}])
    # drive axle: duals merged into one wide wheel per side, 12 rays
    rows += hub_settings(0.52, 0.585, 0.0, 12, (3500000, 1200), (3000000, 1200), (2000000, 3500), (2500000, 1500),
                         6.0, '$hwt_br', 15000)   # see BR_VAR (6500; 7500 before 2026-12-07 step 4)
    for s, d in (('R', 1), ('L', -1)):
        l = s.lower()
        rows.append({'axleBeams': ['axle_R' + s]})
        rows.append(['R' + s, 'hwt_wheel_R' + s, 'hwt_tire_R' + s, 'rwh1' + l, 'rwh2' + l, 9999, 'ra3' + l, d,
                     {'torqueCoupling:': 'ra1' + l, 'torqueArm:': 'ra3' + l}])
    if extra_rows:
        rows += extra_rows
    rows.append({'axleBeams': []})
    return rows


# Brakes (2026-12-07 step 4, runs _033413_semiprotobrake, _034148 / _034818_semiprotobrakesweep): the game's own
# wheel ABS (enableABS) on these hub-only wheels released far too much (65-115 m from 100 km/h instead of 59) and
# shook the cab more, so it is off by default ($hwt_abs = 1 turns it on). Torques picked by the sweep: front 10000,
# drive 6500, trailer 8000 Nm per wheel: 59.2 m at 100 km/h (stock 58.6), cab yaw rate sd 2.2 deg/s (stock 2.1).
# Drive axle 10000 locked and fishtailed (sd 16, art 11 deg on the articulated unit); trailer 9000 was longer again.
ABS_VAR = ['$hwt_abs', 'range', '', 'Brakes', 0, 0, 1, 'ABS', 'ABS on (1) or off (0)', {'stepDis': 1}]
SLIP_VAR = ['$hwt_slip', 'range', '', 'Brakes', 0.15, 0.03, 0.3, 'ABS slip target', 'absSlipRatioTarget', {'stepDis': 0.01}]
BF_VAR = ['$hwt_bf', 'range', 'Nm', 'Brakes', 10000, 2000, 20000, 'Front brake', 'per wheel', {'stepDis': 500}]
BR_VAR = ['$hwt_br', 'range', 'Nm', 'Brakes', 6500, 2000, 20000, 'Drive axle brake', 'per wheel', {'stepDis': 500}]
FD_VAR = ['$hwt_fdamp', 'range', 'Ns/m', 'Suspension', 9000, 3000, 40000, 'Front damper', 'per side', {'stepDis': 500}]
BT_VAR = ['$hwt_bt', 'range', 'Nm', 'Brakes', 8000, 2000, 20000, 'Trailer brake', 'per wheel', {'stepDis': 500}]
BS_VAR = ['$hwt_bspring', 'range', '', 'Brakes', 10, 5, 300, 'Brake hold stiffness', 'brakeSpring factor', {'stepDis': 5}]
# rear damper (2026-12-07 day): the light pair lands a jump with 8 deg cab pitch against stock 4.9; front dampers did
# nothing (step 4), so the rear: $hwt_rdamp, default 15000 = as driven so far; hwt_light2 tries 25000
RD_VAR = ['$hwt_rdamp', 'range', 'Ns/m', 'Suspension', 15000, 5000, 60000, 'Rear damper', 'per side', {'stepDis': 500}]


def tractor_sections(P, articulated):
    """Powertrain, controllers, steering hydro and other non-structure sections."""
    P.extra.setdefault('variables', [['name', 'type', 'unit', 'category', 'default', 'min', 'max', 'title',
                                      'description']]).extend([ABS_VAR, SLIP_VAR, BF_VAR, BR_VAR, FD_VAR, BS_VAR, RD_VAR] +
                                                              ([BT_VAR] if articulated else []))
    torque = [[0, 0], [250, 420], [500, 591], [750, 680], [1000, 732], [1250, 759], [1500, 771], [1750, 760],
              [2000, 726], [2250, 679], [2500, 615], [2750, 516], [3000, 394], [3250, 240], [3500, 86]]
    # stock I6 curve times the boost of the stock turbo_260 part (wastegate 6-7 psi, about x1.45 once spooled),
    # without simulating the turbo. x1.22 flat (first build) topped out at 89-91 km/h with 13.3 t (in game
    # 2026-12-07 02:08, stock pair 99 km/h): spool ramp 1.1 at 750 rpm to 1.45 from 1250 rpm.
    def boost(r):
        return 1.1 if r <= 750 else (1.45 if r >= 1250 else 1.1 + 0.35 * (r - 750) / 500)
    torque = [[r, round(t * boost(r))] for r, t in torque]
    e = P.extra
    e['powertrain'] = [
        ['type', 'name', 'inputName', 'inputIndex'],
        ['combustionEngine', 'mainEngine', 'dummy', 0],
        ['torqueConverter', 'torqueConverter', 'mainEngine', 1],
        ['automaticGearbox', 'gearbox', 'torqueConverter', 1],
        ['shaft', 'driveshaft', 'gearbox', 1, {'friction': 1.74, 'dynamicFriction': 0.00378, 'electricsName': 'driveshaft'}],
        ['differential', 'differential_R', 'driveshaft', 1, {'diffType': 'open', 'uiName': 'Rear Differential'}],
        ['shaft', 'wheelaxleRL', 'differential_R', 1, {'connectedWheel': 'RL', 'breakTriggerBeam': 'axle_RL', 'friction': 0, 'electricsName': 'axle_RL'}],
        ['shaft', 'wheelaxleRR', 'differential_R', 2, {'connectedWheel': 'RR', 'breakTriggerBeam': 'axle_RR', 'friction': 0, 'electricsName': 'axle_RR'}],
    ]
    e['energyStorage'] = [['type', 'name'], ['fuelTank', 'mainTank']]
    e['mainTank'] = {'energyType': 'diesel', 'fuelCapacity': 400, 'startingFuelCapacity': 250}
    e['mainEngine'] = {
        'torque': [['rpm', 'torque']] + torque,
        'idleRPM': 600, 'maxRPM': 2700, 'revLimiterType': 'soft', 'inertia': 2.5, 'friction': 37,
        'dynamicFriction': 0.1, 'engineBrakeTorque': 120,
        'burnEfficiency': [[0, 0.20], [0.1, 0.25], [0.3, 0.32], [0.4, 0.46], [0.7, 0.44], [1, 0.42]],
        'energyStorage': 'mainTank', 'requiredEnergyType': 'diesel',
        'particulates': 0.15, 'instantAfterFireCoef': 0, 'sustainedAfterFireCoef': 0,
        'thermalsEnabled': False,
        'maxTorqueRating': 4000, 'maxOverTorqueDamage': 1500,
        'torqueReactionNodes:': ['hf1tl', 'hf1tr', 'hf2bl'],
        'uiName': 'Engine',
        'soundConfig': 'soundConfig', 'soundConfigExhaust': 'soundConfigExhaust',
        'starterSample': 'event:>Engine>Starter>i6diesel_semi_eng',
        'shutOffSampleEngine': 'event:>Engine>Shutoff>i6diesel_semi_eng',
        'starterVolume': 0.76, 'shutOffVolumeEngine': 0.76, 'starterThrottleKillTime': 1.2,
        'idleRPMStartRate': 2, 'idleRPMStartCoef': 0.8,
    }
    e['soundConfig'] = {
        'sampleName': 'I6D_14900cc_01_1969_engine', 'intakeMuffling': 0.8, 'mainGain': 0,
        'onLoadGain': 1.0, 'offLoadGain': 0.7, 'maxLoadMix': 0.6, 'minLoadMix': 0,
        'lowShelfGain': 0, 'lowShelfFreq': 100, 'highShelfGain': 0, 'highShelfFreq': 4500,
        'eqLowGain': 0, 'eqLowFreq': 350, 'eqLowWidth': 0.25, 'eqHighGain': 0, 'eqHighFreq': 1400,
        'eqHighWidth': 0.1, 'fundamentalFrequencyCylinderCount': 6, 'eqFundamentalGain': 0,
    }
    e['soundConfigExhaust'] = {
        'sampleName': 'I6D_14900cc_01_1969_exhaust', 'mainGain': 0,
        'onLoadGain': 1.0, 'offLoadGain': 0.30, 'maxLoadMix': 0.75, 'minLoadMix': 0,
        'lowShelfGain': -10, 'lowShelfFreq': 70, 'highShelfGain': 0, 'highShelfFreq': 2000,
        'eqLowGain': 0, 'eqLowFreq': 90, 'eqLowWidth': 0.5, 'eqHighGain': 0, 'eqHighFreq': 4000,
        'eqHighWidth': 0.1, 'fundamentalFrequencyCylinderCount': 6, 'eqFundamentalGain': 0,
    }
    e['torqueConverter'] = {'uiName': 'Torque Converter', 'converterDiameter': 0.43, 'converterStiffness': 12,
                            'couplingAVRatio': 0.88, 'stallTorqueRatio': 2.21, 'lockupClutchTorque': 1500,
                            'additionalEngineInertia': 1.5}
    e['gearbox'] = {'uiName': 'Gearbox', 'gearRatios': [-4.716, 0, 7.97, 3.188, 2.021, 1.383, 1.00],
                    'parkLockTorque': 50000, 'friction': 4.69, 'gearboxNode:': ['hf2tl']}
    e['differential_R'] = {'gearRatio': 4.17, 'friction': 18.4, 'dynamicFriction': 0.0088, 'torqueLossCoef': 0.03}
    e['vehicleController'] = {
        'automaticModes': 'RND1', 'calculateOptimalLoadShiftPoints': True,
        'highShiftUpRPM': 2200, 'highShiftDownRPM': 1600, 'lowShiftUpRPM': 1200, 'lowShiftDownRPM': 600,
        'transmissionGearChangeDelay': 2, 'torqueConverterLockupRPM': 1000, 'torqueConverterLockupMinGear': 3,
    }
    ctl = [['fileName'], ['vehicleController', {}]]
    if not articulated:
        ctl.append(['couplings/fifthwheel', {'name': 'fifthwheel'}])
        e['fifthwheel'] = {'fifthwheelNode': 'fwk2',
                           'attachSoundEvent': 'event:>Vehicle>Latches>Mechanics>ussemi_coupler_close',
                           'detachSoundEvent': 'event:>Vehicle>Latches>Mechanics>ussemi_coupler_open',
                           'attachSoundEventVolume': 0.5, 'detachSoundEventVolume': 0.5}
    e['controller'] = ctl
    e['hydros'] = [
        ['id1:', 'id2:'],
        {'beamPrecompression': 1, 'beamType': '|NORMAL', 'beamLongBound': 1, 'beamShortBound': 1},
        {'beamSpring': 12000000, 'beamDamp': 300, 'beamDeform': FLT, 'beamStrength': FLT},
        # anchor on the axle (right of centre) to the left steering arm; +factor = extend on right steer.
        # If steering is reversed in game, flip the sign of factor.
        ['fsa', 'fa6l', {'factor': 0.08, 'steeringWheelLock': 600, 'inRate': 1.0, 'outRate': 1.0}],
        {'beamPrecompression': 1, 'beamType': '|NORMAL', 'beamLongBound': 1, 'beamShortBound': 1},
    ]
    if not articulated:
        e['rails'] = {'hwt_fw_axis': {'links:': ['fwk1', 'fwRig1'], 'looped': False, 'capped': True}}
        e['slidenodes'] = [['id:', 'railName', 'attached', 'fixToRail', 'tolerance', 'spring', 'strength', 'capStrength'],
                           ['fwk2', 'hwt_fw_axis', True, True, 0, 68001000, FLT, FLT]]
    e['input'] = {'FFBcoef': 8}
    e['components'] = electrics_block(TRACTOR_ELEC)
    e['glowMap'] = dict(TRACTOR_GLOW)


# ---------------------------------------------------------------------------
# trailer (53 ft van cage, tandem bogie)
# ---------------------------------------------------------------------------
TR_ST = [-0.26, 1.73, 3.73, 5.72, 7.72, 9.72, 11.73, 13.72, 15.23]   # stock dryvan floor stations
AXLES = [(1, 13.006), (2, 11.766)]
K_BOGIE = 400000


def trailer(P, prm, pre='', dy=0.0, dz=0.0, W=1.29, zmid=2.49, ztop=3.75, zroof=3.95, kingpin=True):
    """Fill Part P with the trailer box. Positions use stock dryvan coordinates
    shifted by (0, dy, dz). pre is prefixed to every node name."""
    n = lambda s: pre + s
    w_floor, w_wall = prm['floor_w'], prm['wall_w']
    cargo = prm.get('cargo', True)
    P.nmod(frictionCoef=0.5)
    P.nmod(nodeMaterial='|NM_METAL')
    P.nmod(collision=True)
    P.nmod(selfCollision=False)
    floor, walls, roof = [], [], []
    for i, y in enumerate(TR_ST):
        y += dy
        side_g = lambda s: ['hwt_dv_floor', 'hwt_dv_wall_' + s.upper()] + (['hwt_dv_front'] if i == 0 else []) + \
            (['hwt_dv_rear'] if i == len(TR_ST) - 1 else [])
        end_g = (['hwt_dv_front'] if i == 0 else []) + (['hwt_dv_rear'] if i == len(TR_ST) - 1 else [])
        if cargo:
            P.nmod(nodeWeight='$=%s + $hwt_cargo / 27' % w_floor, wnum=w_floor)
        else:
            P.nmod(nodeWeight=w_floor)
        for s, sg in (('l', 1), ('r', -1)):
            floor.append(P.node(n('flo%d%s' % (i, s)), sg * W, y, 1.17 + dz, {'group': side_g(s)}))
        floor.append(P.node(n('flo%dc' % i), 0.0, y, 1.17 + dz, {'group': ['hwt_dv_floor'] + end_g}))
        P.nmod(nodeWeight=w_floor)
        for s, sg in (('l', 1), ('r', -1)):
            floor.append(P.node(n('flb%d%s' % (i, s)), sg * W, y, 1.04 + dz, {'group': side_g(s)}))
        P.nmod(nodeWeight=w_wall)
        for s, sg in (('l', 1), ('r', -1)):
            walls.append(P.node(n('wm%d%s' % (i, s)), sg * W, y, zmid + dz,
                                {'group': ['hwt_dv_wall_' + s.upper()] + end_g}))
        for s, sg in (('l', 1), ('r', -1)):
            walls.append(P.node(n('wt%d%s' % (i, s)), sg * W, y, ztop + dz,
                                {'group': ['hwt_dv_wall_' + s.upper(), 'hwt_dv_roof'] + end_g}))
        roof.append(P.node(n('rf%d' % i), 0.0, y, zroof + dz, {'group': ['hwt_dv_roof'] + end_g}))
    P.nmod(group='')
    if kingpin:
        P.nmod(collision=False)
        P.node('kingp1', 0.0, 0.248 + dy, 1.015 + dz, {'nodeWeight': 40})
        P.node('kingp3', 0.0, 0.248 + dy, 0.878 + dz, {
            'nodeWeight': 60, 'tag': 'fifthwheel_v2',
            'importElectrics': ['lowhighbeam', 'reverse', 'signal_L', 'signal_R', 'brakelight_signal_L',
                                'brakelight_signal_R', 'lowhighbeam_signal_L', 'lowhighbeam_signal_R'],
            'importInputs': ['brake', 'parkingbrake'], 'collision': True})
        P.node('kingp2', 0.0, 0.248 + dy, 0.5 + dz, {'nodeWeight': 25})
        P.nmod(collision=True)
        P.nmod(nodeWeight=34)
        P.nmod(group=['hwt_dv_floor'])
        P.sym('kp1', 0.44, 0.63 + dy, 1.025 + dz)
        P.sym('kp3', 0.44, -0.14 + dy, 1.025 + dz)
        P.sym('kp13', 0.22, -0.14 + dy, 1.025 + dz)
        P.node('kp3', 0.0, -0.14 + dy, 1.025 + dz)
        P.nmod(group='')
    # bogie: per axle 2 wheel-axis nodes per side, 2 body nodes; hangers and link mounts on the box
    for k, ya in AXLES:
        ya += dy
        P.nmod(group=['hwt_dv_axle%d' % k])
        P.nmod(nodeWeight=75)
        P.sym(n('tw%do' % k), 1.28, ya, 0.43 + dz)
        P.sym(n('tw%di' % k), 0.65, ya, 0.43 + dz)
        P.node(n('tax%dt' % k), 0.0, ya, 0.62 + dz)
        P.node(n('tax%df' % k), 0.0, ya - 0.30, 0.40 + dz)
        P.nmod(group=['hwt_dv_bogie'])
        P.nmod(nodeWeight=30)
        P.sym(n('thg%d' % k), 0.65, ya, 0.95 + dz)
        P.sym(n('tlm%d' % k), 0.65, ya - 0.55, 0.50 + dz)
    # landing gear legs (fixed, raised; no actuator)
    P.nmod(group=['hwt_dv_feet'])
    P.nmod(nodeWeight=25)
    P.sym(n('fet'), 1.10, 3.14 + dy, 0.05 + dz)
    P.sym(n('fett'), 1.10, 3.14 + dy, 0.87 + dz)
    P.nmod(group='')

    sta = lambda i: [n('flo%dl' % i), n('flo%dc' % i), n('flo%dr' % i), n('flb%dl' % i), n('flb%dr' % i)]
    wst = lambda i: [n('flo%dl' % i), n('flo%dr' % i), n('wm%dl' % i), n('wm%dr' % i), n('wt%dl' % i),
                     n('wt%dr' % i), n('rf%d' % i)]
    last = len(TR_ST) - 1
    P.bmod(**NORMAL)
    # floor
    bstd(P, 18000000, 600, 250000)
    for i in range(len(TR_ST)):
        P.brace(sta(i), 2.85)
        if i < last:
            P.brace(sta(i) + sta(i + 1), 2.85)
    # walls and roof
    bstd(P, 8000000, 300, 80000)
    for i in range(len(TR_ST)):
        P.brace(wst(i), 1.45)
        if i < last:
            P.brace(wst(i) + wst(i + 1), 2.45)
    for i in (0, 4, last):   # end frames + one mid bulkhead against racking
        P.brace(wst(i) + sta(i), 3.0)
    if kingpin:
        bstd(P, 18000000, 600, 232000)
        for kn in ('kingp1', 'kingp2', 'kingp3'):
            for f in sta(0) + sta(1):
                P.beam_once(kn, f)
        P.beam_once('kingp3', 'kingp1')
        P.beam_once('kingp3', 'kingp2')
        bstd(P, 15001000, 500, 300000)
        for a, b in (('kp1r', 'kp1l'), ('kp3r', 'kp3l'), ('kp1r', 'kp3r'), ('kp1l', 'kp3l'), ('kp3r', 'kp3'),
                     ('kp3l', 'kp3'), ('kp3r', 'kp13r'), ('kp3l', 'kp13l'), ('kp13r', 'kp3'), ('kp13l', 'kp3'),
                     ('kp1r', 'kp3l'), ('kp1l', 'kp3r')):
            P.beam_once(a, b)
        P.bmod(beamSpring=15001000, beamDamp=2000)
        for kn in ('kingp1', 'kingp2'):
            for kp in ('kp1l', 'kp1r', 'kp3l', 'kp3r'):
                P.beam_once(kn, kp)
        P.beam_once('kingp1', 'kingp2')
        for s in 'lr':
            for f in ('flo1' + s, 'flo1c', 'flb1' + s, 'flo0' + s):
                P.beam_once('kp1' + s, f)
            for f in ('flo0' + s, 'flo0c', 'flb0' + s, 'flo1' + s):
                P.beam_once('kp3' + s, f)
    # bogie hangers, link mounts and landing gear on the floor
    bstd(P, 15000000, 500, 400000)
    for k, ya in AXLES:
        near = [i for i, y in enumerate(TR_ST) if abs(y - (ya - 0.3)) < 2.2]
        fl = sum((sta(i) for i in near), [])
        hn = [n('thg%dl' % k), n('thg%dr' % k), n('tlm%dl' % k), n('tlm%dr' % k)]
        P.brace(hn, 1.5)
        P.connect(hn, fl, 2.3)
    legs = [n('fetl'), n('fetr'), n('fettl'), n('fettr')]
    P.brace(legs, 2.5)
    P.connect(legs, sta(1) + sta(2), 2.4)
    # axles (rigid)
    bstd(P, 25000000, 500, 1500000)
    for k, ya in AXLES:
        ax = [n('tw%do' % k + s) for s in 'lr'] + [n('tw%di' % k + s) for s in 'lr'] + [n('tax%dt' % k), n('tax%df' % k)]
        for s in 'lr':
            P.beam(n('tw%di%s' % (k, s)), n('tax%dt' % k), {'name': n('axle_T%d%s' % (k, s.upper()))})
        P.brace(ax, 2.7)
    # suspension: springs+dampers, bump stops, trailing links (lower) + V upper links
    P.bmod(beamDeform=FLT, beamStrength=FLT)
    P.bmod(beamSpring=K_BOGIE, beamDamp=8000)
    for k, _ in AXLES:
        for s in 'lr':
            P.beam(n('tw%di%s' % (k, s)), n('thg%d%s' % (k, s)), {'precompressionRange': round(prm['dT'], 4)})
    P.bmod(beamType='|BOUNDED', beamLongBound=1, beamShortBound=1)
    P.bmod(beamSpring=0, beamDamp=0, beamLimitSpring=4000000, beamLimitDamp=25000)
    for k, _ in AXLES:
        for s in 'lr':
            P.beam(n('tw%di%s' % (k, s)), n('thg%d%s' % (k, s)),
                   {'longBoundRange': 0.10, 'shortBoundRange': 0.07, 'boundZone': 0.03})
    P.bmod(**NORMAL)
    P.bmod(beamSpring=20000000, beamDamp=400, beamDeform=FLT, beamStrength=FLT)
    for k, _ in AXLES:
        for s in 'lr':
            P.beam(n('tw%di%s' % (k, s)), n('tlm%d%s' % (k, s)))
            P.beam(n('tax%dt' % k), n('tlm%d%s' % (k, s)))
    P.bmod(**NORMAL)

    # collision/drag skin: side walls, roof, ends
    P.tmod(dragCoef=10)
    P.tmod(group='hwt_dv_box')
    allbox = floor + walls + roof
    cen = P.centre(allbox)
    for i in range(last):
        j = i + 1
        for s in 'lr':
            P.quad(n('flo%d%s' % (i, s)), n('flo%d%s' % (j, s)), n('wm%d%s' % (j, s)), n('wm%d%s' % (i, s)), cen)
            P.quad(n('wm%d%s' % (i, s)), n('wm%d%s' % (j, s)), n('wt%d%s' % (j, s)), n('wt%d%s' % (i, s)), cen)
            P.quad(n('wt%d%s' % (i, s)), n('wt%d%s' % (j, s)), n('rf%d' % j), n('rf%d' % i), cen)
    for i in (0, last):
        P.quad(n('flo%dl' % i), n('wm%dl' % i), n('wm%dr' % i), n('flo%dr' % i), cen)
        P.quad(n('wm%dl' % i), n('wt%dl' % i), n('wt%dr' % i), n('wm%dr' % i), cen)
        P.tri(n('wt%dl' % i), n('rf%d' % i), n('wt%dr' % i), cen)
        P.quad(n('flb%dl' % i), n('flo%dl' % i), n('flo%dr' % i), n('flb%dr' % i), cen)
    if kingpin:
        # kingpin plate underside (facing down): the surface the fifth wheel plate nodes (fw1/fw2/fw3, fwk1, ifwk1)
        # push up on. Without it nothing held the trailer's nose: in game (2026-12-07 02:14) the kingpin sank 0.30 m
        # below fwk2 before the coupler could latch, and the pair never coupled.
        P.tmod(group='hwt_dv_kingpin_plate')
        P.tmod(groundModel='metal')
        P.quad('kp1l', 'kp1r', 'kp3r', 'kp3l', cen)
        P.tmod(groundModel='')
    P.tmod(group='')
    return dict(floor=floor, walls=walls, roof=roof)


def trailer_wheel_rows(pre='', names=('R1', 'R2')):
    rows = hub_settings(0.525, 0.60, 0.0, 12, (3000000, 1000), (2600000, 1000), (1800000, 3000), (2200000, 1300),
                        5.0, '$hwt_bt', 4000)   # see BT_VAR (8000; 4500 before 2026-12-07 step 4)
    for (k, _), nm in zip(AXLES, names):
        for s, d in (('R', 1), ('L', -1)):
            l = s.lower()
            rows.append({'axleBeams': [pre + 'axle_T%d%s' % (k, s)]})
            rows.append([nm + s, 'hwt_wheel_%s%s' % (nm, s), 'hwt_tire_%s%s' % (nm, s),
                         pre + 'tw%do%s' % (k, l), pre + 'tw%di%s' % (k, l), 9999, pre + 'tax%dt' % k, d,
                         {'torqueCoupling:': pre + 'tax%df' % k, 'torqueArm:': pre + 'tax%dt' % k}])
    return rows


def bogie_flex(P, names, dy=0.0, dz=0.0, wheels=True):
    B = 12.381 + dy
    for m in ('bogie_frame_F', 'bogie_frame_M', 'bogie_frame_R', 'bogie_leaf_mount_F', 'bogie_leaf_mount_M',
              'bogie_leaf_mount_R', 'bogie_centerblock'):
        P.fb(m, ['hwt_dv_bogie'], (0, B, dz))
    for (k, ya), nm, off in zip(AXLES, names, (0.0, -1.24)):
        ga = ['hwt_dv_axle%d' % k]
        # + hwt_dv_bogie: with the axle group alone the light trailer logged 'FLEXBODY ERROR on mesh bogie_axle:
        # VY node not found' (2026-12-07; the articulated unit, same rows, did not); bogie_leaf with both never did.
        P.fb('bogie_axle', ga + ['hwt_dv_bogie'], (0, B + off, dz))
        P.fb('bogie_brakes', ga + ['hwt_dv_bogie'], (0, B + off, dz))
        P.fb('bogie_leaf', ga + ['hwt_dv_bogie'], (0, B + off, dz))
        if k == 1:
            P.fb('bogie_arm', ga + ['hwt_dv_bogie'], (0, B, dz))
        else:
            P.fb('bogie_arm', ga + ['hwt_dv_bogie'], (0, B - 1.31, 0.04 + dz), (-5.0, 0, 0), (1, 1.02, 1))
        P.fb('bogie_drum', ['hwt_wheel_%sR' % nm, 'hwt_wheel_%sL' % nm], (0, B + off, dz))
        yw = ya + dy
        for s, sg, rr in (('R', -1, 180), ('L', 1, 0)):
            g = ['hwt_wheel_%s%s' % (nm, s)]
            P.fb('steelwheel_12a_22x10_inner_bare', g, (sg * 0.8, yw, 0.43 + dz), (0, 0, rr), (1, 1, 1))
            P.fb('steelwheel_12a_22x10_outer_bare', g, (sg * 1.13, yw, 0.43 + dz), (0, 0, rr), (1, 1, 1))
            P.fb('tire_02a_22x10_41', g, (sg * 0.8, yw, 0.43 + dz), (0, 0, 0), (1, 1, 1))
            P.fb('tire_02a_22x10_41', g, (sg * 1.13, yw, 0.43 + dz), (0, 0, 0), (1, 1, 1))
    # landing gear (fixed in raised position)
    P.fb('trailer_lg_V2_body', ['hwt_dv_feet'], (0, -1.83 + dy, dz))
    P.fb('trailer_lg_V2_electric_control', ['hwt_dv_feet'], (0, -1.83 + dy, dz))
    P.fb('trailer_lg_V2_feet', ['hwt_dv_feet'], (0, -1.83 + dy, 0.255 + dz))


def mo(base, func):
    return [[base, base + '_' + func]]


def trailer_lights(P, dy=0.0, dz=0.0, X=1.29, front=True, sides=True, ztl=3.909, zsm=3.805, rear_dz=0.0, rear_dy=0.0):
    # rear_dz / rear_dy: the rear frame lamps (brake / signal / side-facing) moved by this much: on the articulated
    # unit's container / box-truck body there is no dryvan rear frame under the box, so the lamps go up by the
    # difference between that box's bottom and the dryvan floor's (2026-12-07 day: they hung below the box)
    L, G = 'halogen_utility_lights', 'halogen_utility_lightglass'
    def light(mesh, grp, pos, rot, ovr):
        P.fb(mesh, [grp], pos, rot, (1, 1, 1), {'materialOverride': ovr})
    # rear: side-facing rectangles + 2 round brake/signal lamps per side, 3 top ID lamps, 2 top clearance
    for s, sg in (('R', -1), ('L', 1)):
        fn = 'lowhighBrakeSignal_' + s
        zr, yr = 0.964 + dz + rear_dz, dy + rear_dy
        light('halogen_utility_rectangle_red', 'hwt_dv_rear', (sg * X, 15.345 + yr, zr), (0, 0, sg * 90),
              [[L, L + '_lowhighbeam']])
        light('halogen_utility_rectangle_red_glass', 'hwt_dv_rear', (sg * X, 15.345 + yr, zr), (0, 0, sg * 90),
              [[G, G + '_lowhighbeam']])
        for x in (1.155, 0.963):
            light('halogen_utility_circle_red', 'hwt_dv_rear', (sg * x, 15.405 + yr, zr), (0, 0, 180),
                  [[L, L + '_' + fn]])
            light('halogen_utility_circle_red_glass', 'hwt_dv_rear', (sg * x, 15.405 + yr, zr), (0, 0, 180),
                  [[G, G + '_' + fn]])
    both = [[L, L + '_lowhighbeam'], [G, G + '_lowhighbeam']]
    for x in (0.0, -0.3, 0.3, 1.155, -1.155):
        light('halogen_utility_rectangle_red', 'hwt_dv_rear', (x, 15.4 + dy, ztl + dz),
              (0, 0, 180), both)
        light('halogen_utility_rectangle_red_glass', 'hwt_dv_rear', (x, 15.4 + dy, ztl + dz),
              (0, 0, 180), both)
    if sides:
        for s, sg in (('R', -1), ('L', 1)):
            ov = [[L, L + '_lowhighSignal_' + s], [G, G + '_lowhighSignal_' + s]]
            for m in ('halogen_utility_rectangle_amber', 'halogen_utility_rectangle_amber_glass'):
                P.fb(m, ['hwt_dv_floor'], (sg * X, 8.001 + dy, 1.147 + dz), (0, 0, sg * 90), (1, 1, 1), {'materialOverride': ov})
                P.fb(m, ['hwt_dv_roof'], (sg * X, 8.001 + dy, zsm + dz), (0, 0, sg * 90), (1, 1, 1),
                     {'materialOverride': both})
    if front:
        for s, sg in (('R', -1), ('L', 1)):
            for m in ('halogen_utility_rectangle_amber', 'halogen_utility_rectangle_amber_glass'):
                P.fb(m, ['hwt_dv_front'], (sg * X, -0.33 + dy, 1.147 + dz), (0, 0, sg * 90), (1, 1, 1), {'materialOverride': both})
                P.fb(m, ['hwt_dv_front'], (sg * 0.95, -0.67 + dy, 1.147 + dz), (0, 0, 0), (1, 1, 1), {'materialOverride': both})
                P.fb(m, ['hwt_dv_front'], (sg * 0.95, -0.67 + dy, 3.805 + dz), (0, 0, 0), (1, 1, 1), {'materialOverride': both})


# ---------------------------------------------------------------------------
# mass bookkeeping
# ---------------------------------------------------------------------------
UNSPRUNG_T = ('fa1', 'fa2', 'fa7', 'fa4', 'fa5', 'fa6', 'fsa', 'fwh', 'ra1', 'ra2', 'ra3', 'ra4', 'ra5', 'rwh')


def is_unsprung_tractor(name):
    return name.startswith(UNSPRUNG_T)


def tractor_loads(P, kingpin_kg):
    """Static spring force per side (N) on the front and rear axle."""
    ms = {n: w for n, w in P.weight.items() if not is_unsprung_tractor(n) and not n.startswith('t')}
    m = sum(ms.values())
    ycg = sum(w * P.pos[n][1] for n, w in ms.items()) / m
    L = Y_RA - Y_FA
    rf = m * (Y_RA - ycg) / L + kingpin_kg * (Y_RA - 3.198) / L
    rr = m * (ycg - Y_FA) / L + kingpin_kg * (3.198 - Y_FA) / L
    return m, ycg, rf * G / 2, rr * G / 2


def trailer_loads(P, pre, dy):
    ms = {n: w for n, w in P.weight.items() if n.startswith(pre) and not n.startswith(pre + 'tw')
          and not n.startswith(pre + 'tax')}
    if pre == '':
        ms = {n: w for n, w in P.weight.items() if not n.startswith(('tw', 'tax'))}
    m = sum(ms.values())
    ycg = sum(w * P.pos[n][1] for n, w in ms.items()) / m
    ykp = 0.248 + dy
    yb = (AXLES[0][1] + AXLES[1][1]) / 2 + dy
    bog = m * (ycg - ykp) / (yb - ykp)
    return m, ycg, bog * G / 4, m - bog


# ---------------------------------------------------------------------------
# builders
# ---------------------------------------------------------------------------
TRACTOR_TARGET = 7200.0
TRAILER_TARGET = 6500.0
HUB_F, HUB_R, HUB_T = 4.0 * 20, 6.0 * 24, 5.0 * 24   # hub node mass per wheel (kg)


def solve_tractor(name, articulated=False, extra_builder=None):
    prm = {'frame_w': 50.0, 'dF': 0.06, 'dR': 0.035}
    for it in range(3):
        P = Part(name)
        tractor(P, prm, articulated)
        info = extra_builder(P) if extra_builder else None
        # tractor-only mass (exclude articulated trailer nodes, which all start with 't')
        tmass = sum(w for n, w in P.weight.items() if not n.startswith('t')) + 2 * HUB_F + 2 * HUB_R
        nframe = sum(1 for n in P.pos if n.startswith(('hf', 'fws2')))
        prm['frame_w'] = round(prm['frame_w'] + (TRACTOR_TARGET - tmass) / nframe, 2)
        kp = KINGPIN_LOAD if not articulated else (info['kingpin_kg'] if info else KINGPIN_LOAD)
        m, ycg, fF, fR = tractor_loads(P, kp)
        prm['dF'] = fF / K_FRONT
        prm['dR'] = fR / K_REAR
    P = Part(name)
    tractor(P, prm, articulated)
    info = extra_builder(P) if extra_builder else None
    return P, prm, info


def build_light():
    P, prm, _ = solve_tractor('hwt_light_body')
    tractor_flex(P)
    tractor_sections(P, False)
    P.extra['pressureWheels'] = tractor_wheels()
    P.extra['refNodes'] = [['ref:', 'back:', 'left:', 'up:', 'leftCorner:', 'rightCorner:'],
                           ['hf3br', 'hf4br', 'hf3bl', 'hf3tr', 'fe1l', 'fe1r']]
    P.extra['cameraExternal'] = {'distance': 10, 'distanceMin': 5, 'offset': {'x': 0, 'y': 1.0, 'z': 1.4}, 'fov': 65}
    head = {
        'information': {'authors': 'hwt prototype', 'name': 'hwt light tractor (prototype)', 'value': 60000},
        'slotType': 'hwt_main',
    }
    d = P.to_dict(head)
    return P, prm, d


def build_trailer():
    prm = {'floor_w': 60.0, 'wall_w': 40.0, 'dT': 0.017}
    for it in range(3):
        P = Part('hwt_light53_body')
        trailer(P, prm)
        mass = P.total_weight() + 4 * HUB_T
        nf = 45
        nw = 45
        scale = (TRAILER_TARGET - (mass - nf * prm['floor_w'] - nw * prm['wall_w'])) / (nf * prm['floor_w'] + nw * prm['wall_w'])
        prm['floor_w'] = round(prm['floor_w'] * scale, 2)
        prm['wall_w'] = round(prm['wall_w'] * scale, 2)
        m, ycg, fT, kp = trailer_loads(P, '', 0.0)
        prm['dT'] = fT / K_BOGIE
    P = Part('hwt_light53_body')
    trailer(P, prm)
    m, ycg, fT, kp = trailer_loads(P, '', 0.0)
    prm['kingpin_kg'] = kp
    prm['ycg'] = ycg
    # flexbodies (stock dryvan meshes)
    P.fb('dryvan_floor_53', ['hwt_dv_floor'])
    P.fb('dryvan_wall_L_53', ['hwt_dv_wall_L'])
    P.fb('dryvan_wall_R_53', ['hwt_dv_wall_R'])
    P.fb('dryvan_roof_53', ['hwt_dv_roof'])
    P.fb('dryvan_front', ['hwt_dv_front'], (0, -1.52, 0))
    P.fb('dryvan_bogierail', ['hwt_dv_floor'], (0, 0.015, 0))
    for m_ in ('dryvan_rearframe', 'dryvan_locks', 'dryvan_reardoor_L', 'dryvan_reardoor_R', 'dryvan_rearguard'):
        P.fb(m_, ['hwt_dv_rear'])
    P.fb('licenseplate', ['hwt_dv_rear'], (0.37, 15.35, 0.78), (0, 0, 180), (1, 1, 1))
    bogie_flex(P, ('R1', 'R2'))
    trailer_lights(P)
    rows = [['name', 'hubGroup', 'group', 'node1:', 'node2:', 'nodeS', 'nodeArm:', 'wheelDir']] + copy.deepcopy(WHEEL_COMMON)
    rows += trailer_wheel_rows('', ('R1', 'R2'))
    rows.append({'axleBeams': []})
    e = P.extra
    e['pressureWheels'] = rows
    e['controller'] = [['fileName'], ['couplings/kingpin', {'name': 'kingpin', 'kingpinNode': 'kingp3'}]]
    e['rails'] = {
        'hwt_5w_plate': {'links:': ['kp3r', 'kp3l'], 'broken:': [], 'looped': False, 'capped': True},
        'hwt_kingpin': {'links:': ['kingp1', 'kingp2'], 'broken:': [], 'looped': False, 'capped': True},
    }
    e['slidenodes'] = [['id:', 'railName', 'attached', 'fixToRail', 'tolerance', 'spring', 'strength', 'capStrength'],
                       ['kp3', 'hwt_5w_plate', True, True, 0.0001, 20001000, FLT, FLT],
                       ['kp13l', 'hwt_5w_plate', True, True, 0.0001, 20001000, FLT, FLT],
                       ['kp13r', 'hwt_5w_plate', True, True, 0.0001, 20001000, FLT, FLT],
                       ['kingp3', 'hwt_kingpin', True, True, 0.0, 20001000, FLT, FLT]]
    e['variables'] = [['name', 'type', 'unit', 'category', 'default', 'min', 'max', 'title', 'description'],
                      ['$hwt_cargo', 'range', 'kg', 'Cargo', 0, 0, 20000, 'Cargo mass',
                       'Extra mass spread over the 27 floor top nodes', {'stepDis': 100}], ABS_VAR, SLIP_VAR, BT_VAR, BS_VAR]
    e['refNodes'] = [['ref:', 'back:', 'left:', 'up:', 'leftCorner:', 'rightCorner:'],
                     ['flb4r', 'flb5r', 'flb4l', 'flo4r', 'flo0l', 'flo0r']]
    e['cameraExternal'] = {'distance': 16, 'distanceMin': 4, 'offset': {'x': 0, 'y': 7.0, 'z': 1.2}, 'fov': 50}
    e['electrics'] = {'allowedIgnitionLevels': [0], 'ignitionLevelOverrideType': 'none'}
    e['components'] = electrics_block(TRAILER_ELEC)
    e['glowMap'] = dict(TRAILER_GLOW)
    head = {
        'information': {'authors': 'hwt prototype', 'name': 'hwt light 53 ft van (prototype)', 'value': 30000},
        'slotType': 'hwt_trailer_main',
    }
    return P, prm, P.to_dict(head)


ART_DY, ART_DZ = 3.198 - 0.248, 1.007 - 0.878   # trailer kingpin on the fifth wheel pin
ART_W, ART_ZTOP, ART_ZROOF = 1.22, 3.62, 3.70    # box sized to the scaled container mesh (dryvan coords)


# Rear underride bar (2026-12-07 day): 3 nodes across the rear at the stock dryvan rear guard's place (its mesh spans
# x +-1.18, y 14.93..15.41, z 0.37..1.03 in dryvan coordinates), beamed to the box's last two floor stations, so a
# car hitting the rear meets a bar, not the bogie. Drawn by our own mesh (underride_dae) on the container and
# box-truck bodies, by the copied dryvan rear guard on the dry van body.
BAR_Y, BAR_Z, BAR_X = 15.36, 0.47, 1.10
UNDERRIDE_MESH = 'hwt_underride_bar'
UNDERRIDE_MAT = 'trailer_base'              # vehicles/common/trailers/main.materials.json: every vehicle sees it
BOX_BOTTOM = 1.24                           # container / box-truck body bottom (articulated coordinates)
DRYVAN_FLOOR_BOTTOM = 0.90                  # the dryvan floor mesh's bottom (dryvan coordinates)


def underride_nodes(P, pre='t', dy=0.0, dz=0.0):
    P.nmod(nodeWeight=15, collision=True, selfCollision=False, frictionCoef=0.5, nodeMaterial='|NM_METAL')
    names = []
    for nm, x in (('ubl', BAR_X), ('ubc', 0.0), ('ubr', -BAR_X)):
        names.append(P.node(pre + nm, x, BAR_Y + dy, BAR_Z + dz, {'group': ['hwt_dv_rear', 'hwt_underride']}))
    P.nmod(group='')
    P.bmod(**NORMAL)
    bstd(P, 6000000, 300, 120000, 250000)      # breakable: a heavy hit can tear the bar off, as a real one bends
    P.beam_once(pre + 'ubl', pre + 'ubc')
    P.beam_once(pre + 'ubc', pre + 'ubr')
    last = len(TR_ST) - 1
    for b in names:
        for f in ('flb%dl', 'flb%dr', 'flo%dc'):
            P.beam_once(b, pre + f % last)
        for f in ('flb%dl', 'flb%dr'):
            P.beam_once(b, pre + f % (last - 1))
    return names


def _box(x0, x1, y0, y1, z0, z1):
    # 12 triangles, outward normals, as (positions, normal) per triangle
    v = [(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0), (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)]
    faces = [((0, 3, 2, 1), (0, 0, -1)), ((4, 5, 6, 7), (0, 0, 1)), ((0, 1, 5, 4), (0, -1, 0)),
             ((2, 3, 7, 6), (0, 1, 0)), ((1, 2, 6, 5), (1, 0, 0)), ((3, 0, 4, 7), (-1, 0, 0))]
    out = []
    for (a, b, c, d), n in faces:
        out.append(((v[a], v[b], v[c]), n))
        out.append(((v[a], v[c], v[d]), n))
    return out


def underride_dae(dy, dz, box_bottom):
    """Our own hand-built mesh (no game file used): the rear bar, two posts up to the box and a rear sill under
    the box for the lamps, in the articulated unit's coordinates. Collada text."""
    y0, y1 = BAR_Y - 0.05 + dy, BAR_Y + 0.07 + dy
    tris = []
    tris += _box(-1.18, 1.18, y0, y1, 0.37 + dz, 0.52 + dz)                    # bar
    for x in (-0.85, 0.85):
        tris += _box(x - 0.05, x + 0.05, y0, y1, 0.52 + dz, box_bottom)        # posts
    tris += _box(-1.22, 1.22, y0 + 0.02, 15.47 + dy, box_bottom - 0.14, box_bottom)   # rear sill
    pos, nor, idx = [], [], []
    for i, (pts, n) in enumerate(tris):
        for p in pts:
            pos += ['%.4f' % c for c in p]
        nor += ['%g' % c for c in n]
        for k in range(3):
            idx += [str(3 * i + k), str(i), '0']
    nv, nt = 3 * len(tris), len(tris)
    m = UNDERRIDE_MESH
    return '\n'.join([
        '<?xml version="1.0" encoding="utf-8"?>',
        '<COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">',
        '<asset><contributor><authoring_tool>hwt semi prototype gen.py (hand-built, no game file)</authoring_tool>'
        '</contributor><unit name="meter" meter="1"/><up_axis>Z_UP</up_axis></asset>',
        '<library_effects><effect id="bar-effect"><profile_COMMON><technique sid="common"><lambert><diffuse>'
        '<color sid="diffuse">0.1 0.1 0.1 1</color></diffuse></lambert></technique></profile_COMMON></effect></library_effects>',
        '<library_materials><material id="bar-material" name="%s"><instance_effect url="#bar-effect"/></material>'
        '</library_materials>' % UNDERRIDE_MAT,
        '<library_geometries><geometry id="bar-mesh" name="%s"><mesh>' % m,
        '<source id="bar-pos"><float_array id="bar-pos-array" count="%d">%s</float_array><technique_common>'
        '<accessor source="#bar-pos-array" count="%d" stride="3"><param name="X" type="float"/><param name="Y" '
        'type="float"/><param name="Z" type="float"/></accessor></technique_common></source>' % (3 * nv, ' '.join(pos), nv),
        '<source id="bar-nor"><float_array id="bar-nor-array" count="%d">%s</float_array><technique_common>'
        '<accessor source="#bar-nor-array" count="%d" stride="3"><param name="X" type="float"/><param name="Y" '
        'type="float"/><param name="Z" type="float"/></accessor></technique_common></source>' % (3 * nt, ' '.join(nor), nt),
        '<source id="bar-uv"><float_array id="bar-uv-array" count="2">0.5 0.5</float_array><technique_common>'
        '<accessor source="#bar-uv-array" count="1" stride="2"><param name="S" type="float"/><param name="T" '
        'type="float"/></accessor></technique_common></source>',
        '<vertices id="bar-vtx"><input semantic="POSITION" source="#bar-pos"/></vertices>',
        '<triangles material="bar-material" count="%d"><input semantic="VERTEX" source="#bar-vtx" offset="0"/>'
        '<input semantic="NORMAL" source="#bar-nor" offset="1"/><input semantic="TEXCOORD" source="#bar-uv" offset="2" '
        'set="0"/><p>%s</p></triangles>' % (nt, ' '.join(idx)),
        '</mesh></geometry></library_geometries>',
        '<library_visual_scenes><visual_scene id="Scene" name="Scene"><node id="%s" name="%s" type="NODE">'
        '<matrix sid="transform">1 0 0 0 0 1 0 0 0 0 1 0 0 0 0 1</matrix><instance_geometry url="#bar-mesh" name="%s">'
        '<bind_material><technique_common><instance_material symbol="bar-material" target="#bar-material"/>'
        '</technique_common></bind_material></instance_geometry></node></visual_scene></library_visual_scenes>' % (m, m, m),
        '<scene><instance_visual_scene url="#Scene"/></scene>',
        '</COLLADA>', ''])


# the dry van look (box = 'dryvan'): the stock dryvan meshes copied on the player's PC by semiassets.lua into
# /vehicles/us_semi/hwt_dryvan.dae as hwt_dryvan_<name> (nothing of them is in this repo); the box nodes then use the
# stock dryvan's own width and heights
DV_MESHES = (('hwt_dryvan_floor_53', ['hwt_dv_floor'], (0, 0, 0)), ('hwt_dryvan_wall_L_53', ['hwt_dv_wall_L'], (0, 0, 0)),
             ('hwt_dryvan_wall_R_53', ['hwt_dv_wall_R'], (0, 0, 0)), ('hwt_dryvan_roof_53', ['hwt_dv_roof'], (0, 0, 0)),
             ('hwt_dryvan_front', ['hwt_dv_front'], (0, -1.52, 0)), ('hwt_dryvan_bogierail', ['hwt_dv_floor'], (0, 0.015, 0)),
             ('hwt_dryvan_rearframe', ['hwt_dv_rear'], (0, 0, 0)), ('hwt_dryvan_locks', ['hwt_dv_rear'], (0, 0, 0)),
             ('hwt_dryvan_reardoor_L', ['hwt_dv_rear'], (0, 0, 0)), ('hwt_dryvan_reardoor_R', ['hwt_dv_rear'], (0, 0, 0)),
             ('hwt_dryvan_rearguard', ['hwt_underride', 'hwt_dv_rear'], (0, 0, 0)))


def build_articulated(trl_prm, box='container', part_name='hwt_art_body', slot='hwt_art_main'):
    tprm = {'floor_w': trl_prm['floor_w'], 'wall_w': trl_prm['wall_w'], 'dT': trl_prm['dT'], 'cargo': False}
    dims = dict(W=1.29, ztop=3.75, zroof=3.95) if box == 'dryvan' else dict(W=ART_W, ztop=ART_ZTOP, zroof=ART_ZROOF)

    def add_trailer(P):
        trailer(P, tprm, pre='t', dy=ART_DY, dz=ART_DZ, kingpin=False, **dims)
        underride_nodes(P, 't', ART_DY, ART_DZ)
        # hinge: fwk1/fwk2 (tractor pin axis) carry the box like the stock kingpin nodes
        P.bmod(**NORMAL)
        bstd(P, 18000000, 600, 232000)
        for kn in ('fwk1', 'fwk2'):
            for i in (0, 1):
                for f in ('tflo%dl', 'tflo%dc', 'tflo%dr', 'tflb%dl', 'tflb%dr'):
                    P.beam_once(kn, f % i)
        m, ycg, fT, kp = trailer_loads(P, 't', ART_DY)
        return {'kingpin_kg': kp, 'fT': fT, 'm': m}

    P, prm, info = solve_tractor(part_name, True, add_trailer)
    tprm['dT'] = info['fT'] / K_BOGIE
    # rebuild once more with the trailer spring preload settled
    P = Part(part_name)
    tractor(P, prm, True)
    info = add_trailer(P)
    tractor_flex(P)
    # trailer visuals from vehicles/common only (dryvan meshes are not visible to us_semi)
    yc = (-0.72 + 15.43) / 2 + ART_DY
    if box == 'vanbox':
        # look test (2026-12-07 step 4): the common box-truck body (vehicles/common/pickup van_cargobox meshes, ~4.4k
        # triangles against the container's 11k) stretched to the same 53 ft x 2.44 m x 2.59 m box as the container.
        # Source box (m): x +-1.20, y 0.10..4.50, z 0.75..2.95; scale about the mesh origin, then pos.
        sx, sy, sz = ART_W / 1.20, 16.19 / 4.40, 2.59 / 2.20
        y0, z0 = yc - 16.19 / 2, 1.24
        py, pz = y0 - sy * 0.10, z0 - sz * 0.75
        for m_, g in (('van_cargobox_floorframe', ['hwt_dv_floor']), ('van_cargobox_front', ['hwt_dv_front']),
                      ('van_cargobox_roof', ['hwt_dv_roof']), ('van_cargobox_roofcorner', ['hwt_dv_roof', 'hwt_dv_front']),
                      ('van_cargobox_wall_L', ['hwt_dv_wall_L']), ('van_cargobox_wall_R', ['hwt_dv_wall_R'])):
            P.fb(m_, g, (0, py, pz), None, (round(sx, 4), round(sy, 4), round(sz, 4)))
        # rear doors not stretched along y (they are 9 cm thick): moved to the box's rear end instead
        for m_ in ('van_cargobox_reardoor_L', 'van_cargobox_reardoor_R'):
            P.fb(m_, ['hwt_dv_rear'], (0, y0 + 16.19 - 4.50, pz), None, (round(sx, 4), 1.0, round(sz, 4)))
    elif box == 'dryvan':
        for m_, g, (px, py_, pz_) in DV_MESHES:
            P.fb(m_, g, (px, py_ + ART_DY, pz_ + ART_DZ))
    else:
        P.fb('shipping_container_simple_40ft', ['hwt_dv_floor', 'hwt_dv_wall_L', 'hwt_dv_wall_R', 'hwt_dv_roof'],
             (0, yc, 1.24), None, (1.0, 1.325, 1.0))
    if box != 'dryvan':
        P.fb(UNDERRIDE_MESH, ['hwt_underride', 'hwt_dv_rear'])
    bogie_flex(P, ('T1', 'T2'), ART_DY, ART_DZ)
    if box == 'dryvan':
        # the dryvan's own lamp places (on the copied rear frame), as on hwt_light53
        trailer_lights(P, ART_DY, ART_DZ, X=1.29, front=False, sides=True)
    else:
        # no rear frame under these boxes: the rear lamps go up onto the box's rear face, just above its bottom edge,
        # and 6 cm back so they are not inside the doors
        trailer_lights(P, ART_DY, ART_DZ, X=ART_W, front=False, sides=True, ztl=3.66, zsm=3.56,
                       rear_dz=round(BOX_BOTTOM - (DRYVAN_FLOOR_BOTTOM + ART_DZ), 3), rear_dy=0.06)
    tractor_sections(P, True)
    P.extra['pressureWheels'] = tractor_wheels(trailer_wheel_rows('t', ('T1', 'T2')))
    P.extra['refNodes'] = [['ref:', 'back:', 'left:', 'up:', 'leftCorner:', 'rightCorner:'],
                           ['hf3br', 'hf4br', 'hf3bl', 'hf3tr', 'fe1l', 'fe1r']]
    P.extra['cameraExternal'] = {'distance': 20, 'distanceMin': 6, 'offset': {'x': 0, 'y': 7.0, 'z': 1.6}, 'fov': 60}
    gl = dict(TRACTOR_GLOW)
    gl.update(TRAILER_GLOW)
    P.extra['glowMap'] = gl
    P.extra['components'] = electrics_block(TRACTOR_ELEC)
    head = {
        'information': {'authors': 'hwt prototype', 'name': 'hwt articulated tractor + 53 ft box (prototype)', 'value': 90000},
        'slotType': slot,
    }
    return P, prm, info, P.to_dict(head)


# ---------------------------------------------------------------------------
def write(path, text):
    path = os.path.join(OUT, path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(text)


def pc(model, main, vars_=None):
    d = {'format': 2, 'model': model, 'mainPartName': main, 'parts': {}}
    if vars_:
        d['vars'] = vars_
    return json.dumps(d, indent=2) + '\n'


def info(cfg, desc, typ, weight, value, pop, extra=None):
    d = {'Configuration': cfg, 'Description': desc, 'Type': typ, 'Population': pop, 'Weight': weight,
         'Value': value, 'Config Type': 'Custom'}
    if extra:
        d.update(extra)
    return json.dumps(d, indent=2) + '\n'


HEADER_T = """hwt prototype - light tractor. Generated by proto/build/gen.py; edit the generator, not this file.
One frame+cab cage (FLT_MAX beams), solid axles, merged rear duals, hub-only wheels,
stock us_semi meshes mapped onto own node groups. Fifth wheel uses the stock node layout."""
HEADER_V = """hwt prototype - light 53 ft dry van. Generated by proto/build/gen.py; edit the generator, not this file.
Box cage (FLT_MAX beams), tandem beam axles, single wide wheels, stock dryvan meshes.
Cargo = $hwt_cargo kg spread over the floor nodes."""
HEADER_A = """hwt prototype - tractor and 53 ft box as ONE vehicle. Generated by proto/build/gen.py.
The box is beamed to the fifth-wheel pin nodes fwk1/fwk2 (vertical hinge); the plate still rocks on fws4.
Box look: vehicles/common shipping container mesh scaled to 53 ft (dryvan meshes are not visible here)."""


# abs, slip target, front, drive, trailer (Nm per wheel)
# Record of the brake sweep (configs no longer written). round 1 (run 20261207_034148): b1 ABS 0.08 9000/10000/5500 92.8 m at 100; b2 ABS 0.08 9000/7000/6500 114.5 m;
# b3 ABS 0.15 9000/7000/6500 74.5 m; b4 no ABS 8000/6000/6000 65.6 m, cab yaw sd 2.0 (stock 2.1). ABS releases far
# too much on hub-only wheels: dropped. Round 2, no ABS, more on the trailer:
# round 2 (run 20261207_034818): b1 60.3 m sd 2.3, b2 59.2 m sd 3.2, b3 59.2 m sd 2.2 (chosen), b4 63.6 m sd 2.2.
BRAKE_SWEEP = {
    'b1': (0, 0.15, 9000, 7000, 7000),
    'b2': (0, 0.15, 9000, 7500, 8000),
    'b3': (0, 0.15, 10000, 6500, 8000),
    'b4': (0, 0.15, 8000, 7000, 9000),
}


def main():
    PT, prmT, dT = build_light()
    PV, prmV, dV = build_trailer()
    PA, prmA, infoA, dA = build_articulated(prmV)
    write('vehicles/us_semi/hwt_semi_light.jbeam', dumps_jbeam({'hwt_light_body': dT}, HEADER_T))
    write('vehicles/dryvan/hwt_trailer_light.jbeam', dumps_jbeam({'hwt_light53_body': dV}, HEADER_V))
    write('vehicles/us_semi/hwt_articulated.jbeam', dumps_jbeam({'hwt_art_body': dA}, HEADER_A))
    write('vehicles/us_semi/hwt_light.pc', pc('us_semi', 'hwt_light_body'))
    write('vehicles/dryvan/hwt_light53.pc', pc('dryvan', 'hwt_light53_body', {'$hwt_cargo': 0}))
    write('vehicles/us_semi/hwt_articulated.pc', pc('us_semi', 'hwt_art_body'))
    # render A/B (2026-12-07 step 4): the same three with every mesh (HIDDEN_MESHES not dropped), own part names,
    # Population 0, no info files: for semi-proto-bench only. Not for shipping.
    global FULL_MESHES
    FULL_MESHES = True
    _, _, dTf = build_light()
    _, _, dVf = build_trailer()
    _, _, _, dAf = build_articulated(prmV, part_name='hwt_art_body_full', slot='hwt_art_main_full')
    FULL_MESHES = False
    dTf['slotType'], dVf['slotType'] = 'hwt_main_full', 'hwt_trailer_main_full'
    write('vehicles/us_semi/hwt_semi_light_full.jbeam', dumps_jbeam({'hwt_light_body_full': dTf}, HEADER_T))
    write('vehicles/dryvan/hwt_trailer_light_full.jbeam', dumps_jbeam({'hwt_light53_body_full': dVf}, HEADER_V))
    write('vehicles/us_semi/hwt_articulated_full.jbeam', dumps_jbeam({'hwt_art_body_full': dAf}, HEADER_A))
    write('vehicles/us_semi/hwt_light_full.pc', pc('us_semi', 'hwt_light_body_full'))
    write('vehicles/dryvan/hwt_light53_full.pc', pc('dryvan', 'hwt_light53_body_full', {'$hwt_cargo': 0}))
    write('vehicles/us_semi/hwt_articulated_full.pc', pc('us_semi', 'hwt_art_body_full'))
    global BARE_MESHES
    BARE_MESHES = True
    _, _, dTb = build_light()
    _, _, dVb = build_trailer()
    _, _, _, dAb = build_articulated(prmV, part_name='hwt_art_body_bare', slot='hwt_art_main_bare')
    BARE_MESHES = False
    dTb['slotType'], dVb['slotType'] = 'hwt_main_bare', 'hwt_trailer_main_bare'
    write('vehicles/us_semi/hwt_semi_light_bare.jbeam', dumps_jbeam({'hwt_light_body_bare': dTb}, HEADER_T))
    write('vehicles/dryvan/hwt_trailer_light_bare.jbeam', dumps_jbeam({'hwt_light53_body_bare': dVb}, HEADER_V))
    write('vehicles/us_semi/hwt_articulated_bare.jbeam', dumps_jbeam({'hwt_art_body_bare': dAb}, HEADER_A))
    write('vehicles/us_semi/hwt_light_bare.pc', pc('us_semi', 'hwt_light_body_bare'))
    write('vehicles/dryvan/hwt_light53_bare.pc', pc('dryvan', 'hwt_light53_body_bare', {'$hwt_cargo': 0}))
    write('vehicles/us_semi/hwt_articulated_bare.pc', pc('us_semi', 'hwt_art_body_bare'))
    # front damper sweep (2026-12-07 step 4, run 20261207_045254_semiprotodamp): $hwt_fdamp 9000 / 15000 / 22000 left
    # the light pair's landing pitch at 8.1 deg (stock 4.9) and changed nothing else measurable: kept at 9000, configs
    # no longer written
    # look variant: same physics, the common box-truck body instead of the container (Population 0: shots only)
    PB, _, _, dB = build_articulated(prmV, 'vanbox', 'hwt_artv_body', 'hwt_artv_main')
    write('vehicles/us_semi/hwt_articulated_vbox.jbeam', dumps_jbeam({'hwt_artv_body': dB}, HEADER_A.replace(
        'shipping container mesh scaled to 53 ft', 'box-truck body (van_cargobox) meshes stretched to 53 ft')))
    write('vehicles/us_semi/hwt_articulated_vbox.pc', pc('us_semi', 'hwt_artv_body'))
    # our own hand-built underride bar + rear sill mesh (container and box-truck bodies)
    write('vehicles/us_semi/hwt_underride.dae', underride_dae(ART_DY, ART_DZ, BOX_BOTTOM))
    # dry van look (2026-12-07 day): needs the meshes semiassets.lua copies on the player's PC first; without them
    # the box is invisible (missing flexbody meshes only log). Population 0: test only.
    PD, _, _, dD = build_articulated(prmV, 'dryvan', 'hwt_artdv_body', 'hwt_artdv_main')
    write('vehicles/us_semi/hwt_articulated_dv.jbeam', dumps_jbeam({'hwt_artdv_body': dD}, HEADER_A.replace(
        'vehicles/common shipping container mesh scaled to 53 ft (dryvan meshes are not visible here)',
        'the stock dryvan meshes, copied on the player PC into vehicles/us_semi/hwt_dryvan.dae by semiassets.lua')))
    write('vehicles/us_semi/hwt_articulated_dv.pc', pc('us_semi', 'hwt_artdv_body'))
    # light pair, stop-shake / jump-pitch try (2026-12-07 day): same parts, config variables only
    write('vehicles/us_semi/hwt_light2.pc', pc('us_semi', 'hwt_light_body', {'$hwt_bspring': 150, '$hwt_rdamp': 25000}))
    write('vehicles/dryvan/hwt_light53_2.pc', pc('dryvan', 'hwt_light53_body', {'$hwt_cargo': 0, '$hwt_bspring': 150}))
    paint = {'defaultPaintName1': 'Solar Yellow', 'defaultPaintName2': 'Black', 'defaultPaintName3': 'Black'}
    tmass = sum(PT.weight.values()) + 2 * HUB_F + 2 * HUB_R
    vmass = sum(PV.weight.values()) + 4 * HUB_T
    amass = sum(PA.weight.values()) + 2 * HUB_F + 2 * HUB_R + 4 * HUB_T
    write('vehicles/us_semi/info_hwt_light.json',
          info('hwt light (prototype)', 'Coarse-node T82 day cab tractor for traffic tests.', 'Truck',
               round(tmass), 60000, 500, dict(paint, Drivetrain='RWD', Transmission='Automatic',
                                               **{'Fuel Type': 'Diesel', 'Body Style': 'Fifth Wheel Truck'})))
    write('vehicles/dryvan/info_hwt_light53.json',
          info('hwt light 53ft (prototype)', 'Coarse-node 53 ft dry van for traffic tests.', 'Trailer',
               round(vmass), 30000, 500, {'defaultPaintName1': 'White', 'defaultPaintName2': 'White',
                                          'defaultPaintName3': 'White'}))
    write('vehicles/us_semi/info_hwt_articulated.json',
          info('hwt articulated (prototype)', 'Tractor and 53 ft box as one vehicle, for traffic tests.', 'Truck',
               round(amass), 90000, 500, dict(paint, Drivetrain='RWD', Transmission='Automatic')))
    write('vehicles/us_semi/info_hwt_articulated_dv.json',
          info('hwt articulated, dry van (prototype)', 'Look test: stock dry van meshes copied at runtime.', 'Truck',
               round(amass), 90000, 0, dict(paint, Drivetrain='RWD', Transmission='Automatic')))
    write('vehicles/us_semi/info_hwt_articulated_vbox.json',
          info('hwt articulated, box body (prototype)', 'Look test: box-truck body stretched to 53 ft.', 'Truck',
               round(amass), 90000, 0, dict(paint, Drivetrain='RWD', Transmission='Automatic')))

    for nm, P, mass in (('hwt_light', PT, tmass), ('hwt_light53', PV, vmass), ('hwt_articulated', PA, amass)):
        nb = sum(1 for b in P.beams if isinstance(b, list))
        nt = sum(1 for t in P.tris if isinstance(t, list))
        print('%-16s nodes=%d beams=%d tris=%d flex=%d mass=%.0f kg' % (
            nm, len(P.pos), nb, nt, sum(1 for f in P.flex if isinstance(f, list)), mass))
    m, ycg, fF, fR = tractor_loads(PT, 0)
    print('tractor solo: sprung %.0f kg, cg y %.2f, spring force/side F %.0f N R %.0f N' % (m, ycg, fF, fR))
    m, ycg, fF, fR = tractor_loads(PT, KINGPIN_LOAD)
    print('tractor coupled (kingpin %.0f kg): F %.0f N R %.0f N; preload dF %.3f m dR %.3f m; frame node %.1f kg' % (
        KINGPIN_LOAD, fF, fR, prmT['dF'], prmT['dR'], prmT['frame_w']))
    print('trailer: floor node %.1f kg wall node %.1f kg, cg y %.2f, kingpin load %.0f kg, bogie spring/side %.3f m' % (
        prmV['floor_w'], prmV['wall_w'], prmV['ycg'], prmV['kingpin_kg'], prmV['dT']))
    print('articulated: kingpin share %.0f kg, dF %.3f dR %.3f' % (infoA['kingpin_kg'], prmA['dF'], prmA['dR']))


if __name__ == '__main__':
    main()
