package ass


Texture :: struct {
    width:     i32,
    height:    i32,
    channels:  i32,
    pixels:    []byte,
    gpu_index: u32 `serialize:"false"`,
}
