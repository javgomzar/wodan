package ass

import "core:log"
import "core:slice"
import "core:container/pool"


Topology :: enum u32 {
    Point,
    Line,
    Line_Strip,
    Triangle,
    Triangle_Strip,
}

Material :: struct {
    id:             ID,
    name:           string,
    base_color:     [4]f32,
    metallic:       f32,
    roughness:      f32,
    emissive:       [3]f32,
    specular:       f32,
    texture: struct {
        color:    ID,
        normal:   ID,
        pbr:      ID,
        emissive: ID,
        specular: ID,
    },
    link: ^Material,
}

default_material := Material{
    name       = "Default",
    base_color = {0.5, 0.5, 0.5, 1.0},
    metallic   = 1.0,
    roughness  = 1.0,
}

get_default_material :: proc(color: [4]f32 = {0.5, 0.5, 0.5, 1.0}, texture: ID = 0) -> (result: Material) {
    result = default_material
    result.base_color = color
    result.texture.color = texture
    return
}

Primitive :: struct {
    topology:         Topology,
    indices:          []u32,
    positions:        []Vertex_Position,
    attributes:       []Vertex_Attributes,
    joints:           []Vertex_Joint,
    material:         ID,
    position_offset:  int `serialize:"false"`,
    attribute_offset: int `serialize:"false"`,
    joint_offset:     int `serialize:"false"`,
    index_offset:     int `serialize:"false"`,
}


Mesh :: struct {
    id:         ID,
    name:       string,
    link:       ^Mesh,
    primitives: []Primitive,
}

release_mesh :: proc(mesh: ^Mesh) {
    delete(mesh.name)
    for primitive in mesh.primitives {
        if len(primitive.positions) > 0  do delete(primitive.positions)
        if len(primitive.indices) > 0    do delete(primitive.indices)
        if len(primitive.attributes) > 0 do delete(primitive.attributes)
        if len(primitive.joints) > 0     do delete(primitive.joints)
    }
    delete(mesh.primitives)
}
